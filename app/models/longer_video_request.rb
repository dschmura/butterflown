# Someone asking the site admins to allow one video past the usual limits, in one community.
# See /docs/developer/longer-videos.
class LongerVideoRequest < ApplicationRecord
  include Trackable

  NOTE_MAX_LENGTH = 500
  KEPT_FOR = 180.days
  # A file here hasn't become a video anyone can watch, so its permission is still there to use.
  UNUSED_STATES = %w[waiting failed].freeze

  belongs_to :workspace
  belongs_to :user
  belongs_to :decided_by, class_name: "User", optional: true
  belongs_to :stored_file, optional: true

  encrypts :note
  normalizes :note, with: ->(note) { note.strip.presence }

  validates :note, length: { maximum: NOTE_MAX_LENGTH }
  validates :seconds, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: ->(_) { LongerVideos.seconds } }, allow_nil: true
  validates :bytes, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: ->(_) { LongerVideos.bytes } }

  scope :waiting, -> { where(approved_at: nil, declined_at: nil) }
  scope :waiting_first, -> { order(Arel.sql("approved_at IS NULL AND declined_at IS NULL DESC"), created_at: :desc) }
  scope :stale, -> { where(created_at: ...KEPT_FOR.ago) }

  after_create_commit -> { LongerVideoAskedNotifier.with(record: self).deliver }

  # The permission this person can still use here, if any.
  def self.usable_by(user, workspace)
    return unless user && workspace && LongerVideos.enabled?

    where(user:, workspace:, approved_at: LongerVideos.good_for.ago..).order(:approved_at).includes(:stored_file).find(&:usable?)
  end

  def waiting? = approved_at.nil? && declined_at.nil?

  def lapses_at = approved_at + LongerVideos.good_for

  def usable?
    approved_at.present? && lapses_at.future? && (stored_file.nil? || stored_file.state.in?(UNUSED_STATES))
  end

  # One video holds it at a time, so an upload that dropped or failed gives way to the next try.
  def use_for!(file)
    with_lock do
      next false unless usable?

      StoredFile.where(id: stored_file_id).update_all(longer_video: false)
      file.update_columns(longer_video: true)
      update!(stored_file: file)
      true
    end
  end

  def approve!(by:) = decide!(approved_at: Time.current, decided_by: by)

  def decline!(by:) = decide!(declined_at: Time.current, decided_by: by)

  private

  # False for one already answered, so two site admins never both answer it.
  def decide!(**answer)
    decided = with_lock { waiting? && update!(answer) }
    LongerVideoAnsweredNotifier.with(record: self).deliver if decided
    decided
  end

  def tracked_update_action(changes)
    return "longer_video_request.approved" if changes.key?("approved_at")
    return "longer_video_request.declined" if changes.key?("declined_at")

    "longer_video_request.used"
  end

  # The site admins' own record, never the community's: neither its members nor its admins see who asked.
  def activity_visibility(_action) = "admin"

  def activity_workspace = nil
end
