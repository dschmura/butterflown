# A member asking for a resource to be removed or changed. The requester stops seeing it at once;
# the author or the admins answer. See /docs/developer/moderation.
class RemovalRequest < ApplicationRecord
  include Tenanted
  include Moderation::Audited

  RECIPIENTS = %w[author admins both].freeze
  OUTCOMES = %w[removed changed kept].freeze
  ANSWER_WITHIN = 3.days

  class AlreadyDecided < StandardError; end

  # Optional so a missing resource fails as one they can't see, and ids can't be probed.
  belongs_to :memory_resource, optional: true
  belongs_to :requester, class_name: "User"
  belongs_to :decided_by, class_name: "User", optional: true

  encrypts :reason

  enum :recipients, RECIPIENTS.index_by(&:itself), prefix: :to, validate: true
  enum :outcome, OUTCOMES.index_by(&:itself), prefix: true, validate: { allow_nil: true }

  before_validation :take_from_the_resource, :send_anonymous_through_admins, :start_the_clock, on: :create

  validates :reason, presence: true
  validate :requester_sees_it, :not_their_own, on: :create

  scope :open, -> { where(decided_at: nil) }
  scope :overdue, ->(now: Time.current) { open.where(due_at: ..now) }
  scope :made_by, ->(user) { where(requester: user) }

  def open? = decided_at.nil?

  def answered_by_admins? = to_admins? || to_both?

  # A request about an anonymous memory reaches its author only through an admin.
  def reaches_author? = to_author? || to_both? || relayed_at.present?

  def anonymous_author? = memory_resource.credit.anonymous?

  def involved = [ requester, memory_resource&.contributor ]

  def handlers
    answered_by_admins? ? Moderation.admins_for(workspace, involving: involved) : []
  end

  def handled_by?(user) = user.present? && handlers.include?(user)

  # Who sees "removal requested" on the resource while it is open.
  def shown_to?(user)
    (user&.id == memory_resource.contributor_id && reaches_author?) || handled_by?(user)
  end

  def decide!(outcome, by:)
    while_open do
      update!(outcome: outcome, decided_by: by, decided_at: Time.current)
      outcome_removed? ? memory_resource.hide! : memory_resource.bring_back!
      audit!("removal_request.decided", by: by, metadata: { "outcome" => outcome, "decided_by" => by.id })
    end
  end

  def hide_now!(by:)
    while_open do
      update!(hid_at: hid_at || Time.current)
      memory_resource.hide!
      audit!("removal_request.hidden", by: by, metadata: { "hidden_by" => by.id })
    end
  end

  def relay!(by:)
    while_open do
      update!(relayed_at: Time.current)
      audit!("removal_request.relayed", by: by, metadata: { "relayed_by" => by.id })
    end
  end

  private

  # Under the row lock, so a decision landing first is seen, and the audit row rolls back with the act.
  def while_open
    transaction do
      lock!
      raise AlreadyDecided unless open?

      yield
    end
  end

  def take_from_the_resource
    self.workspace = memory_resource.memory.workspace if memory_resource
  end

  def send_anonymous_through_admins
    self.recipients = "admins" if memory_resource && anonymous_author?
  end

  def start_the_clock
    self.due_at ||= ANSWER_WITHIN.from_now
  end

  def requester_sees_it
    return if requester.nil?
    return if memory_resource && MemoryResource.visible_to(requester).exists?(memory_resource.id)

    errors.add(:memory_resource, :not_visible)
  end

  def not_their_own
    errors.add(:memory_resource, :your_own) if requester_id.present? && requester_id == memory_resource&.contributor_id
  end
end
