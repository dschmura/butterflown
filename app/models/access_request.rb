class AccessRequest < ApplicationRecord
  include Trackable

  belongs_to :admitted_by, class_name: "User", optional: true
  belongs_to :declined_by, class_name: "User", optional: true

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  # Declared after `normalizes` so the cipher wraps the normalized value, as on User.
  encrypts :email_address, deterministic: true, downcase: true

  validates :email_address, presence: true, uniqueness: true,
                            format: { with: User::EMAIL_FORMAT }
  validates :note, length: { maximum: 500 }

  scope :pending, -> { where(pending_condition) }
  scope :pending_first, -> { order(Arel::Nodes::Descending.new(Arel::Nodes::Grouping.new(pending_condition)), created_at: :desc) }
  scope :undigested, -> { pending.where(digested_at: nil) }
  scope :stale, -> { where(last_touched.lt(180.days.ago)) }

  def self.pending_condition
    arel_table[:admitted_at].eq(nil).and(arel_table[:declined_at].eq(nil))
  end

  def self.last_touched
    Arel::Nodes::NamedFunction.new("COALESCE", [ arel_table[:admitted_at], arel_table[:declined_at], arel_table[:created_at] ])
  end

  def self.request!(email, note: nil)
    return if User.exists?(email_address: email) || exists?(email_address: email)

    create!(email_address: email, note: note)
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    nil
  end

  def self.admitted?(email)
    return false unless Rails.configuration.x.signup.access_requests

    where.not(admitted_at: nil).exists?(email_address: email)
  end

  # Called inside a sign-up's transaction, so a rolled-back sign-up keeps the request.
  def self.fulfilled_by(user)
    where(email_address: user.email_address).delete_all
  end

  def decided?
    admitted_at? || declined_at?
  end

  def admit!(by:)
    decide!(admitted_at: Time.current, admitted_by: by)
  end

  def decline!(by:)
    decide!(declined_at: Time.current, declined_by: by)
  end

  # Removal is a delete, which Trackable never sees, so the row is written before it goes.
  def remove!
    transaction do
      create_activity("access_request.removed")
      destroy!
    end
  end

  private

  def decide!(attributes)
    with_lock do
      next false if decided?

      update!(attributes)
    end
  end

  def track_creation; end

  # A decision is named for what it was; any other change stays a generic update.
  def tracked_update_action(changes)
    return "access_request.admitted" if decided_now?(changes, "admitted_at")
    return "access_request.declined" if decided_now?(changes, "declined_at")

    super
  end

  def decided_now?(changes, column)
    before, after = changes[column]
    before.nil? && after.present?
  end

  def activity_visibility(_action)
    "admin"
  end

  def activity_workspace
    nil
  end
end
