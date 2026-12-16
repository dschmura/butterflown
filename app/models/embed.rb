# A video or sound on another site: its title and thumbnail, kept here so a reader's page asks the site for nothing
# until they open the player. See /docs/developer/embeds.
class Embed < ApplicationRecord
  include HoldsFiles
  include ActionText::Attachable

  # `unavailable` is the site's own answer; `unread` is no answer, after every try.
  STATES = %w[waiting ready unavailable unread].freeze
  # Not under vnd.actiontext, whose attachments Lexxy styles as mentions, with a picture the size of a letter.
  CONTENT_TYPE = "application/vnd.embed"
  CHECKED_FOR = 1.day

  belongs_to :workspace
  belongs_to :creator, class_name: "User", optional: true
  belongs_to :holder, polymorphic: true, optional: true

  holds_file :thumbnail, kinds: %i[image]
  encrypts :title
  normalizes :title, with: ->(title) { StoredFile::Details.text(title)&.truncate(300) }

  validates :state, inclusion: { in: STATES }
  validates :provider, inclusion: { in: Provider::ALL.map(&:name) }
  validates :media_key, presence: true

  scope :unclaimed, -> { where(holder_id: nil, created_at: ...StoredFiles.config.sweep_after.ago) }

  delegate :page_url, :player_url, :oembed_url, to: :media

  # nil for an address that is no provider's; the caller keeps its link.
  def self.from_address(address, by:, workspace:, holder: nil)
    media = Provider.media_in(address) or return

    create!(provider: media.name, media_key: media.key, creator: by, workspace:, holder:).tap { FetchJob.perform_later(it) }
  end

  def media = Provider::Media.new(provider: Provider.find(provider), key: media_key)

  def provider_label = media.label

  def visible_to?(user) = !user.nil? && (holder ? holder.embed_visible_to?(user, self) : user == creator)

  # One guarded write, so two saves never both take it.
  def claim!(holder:)
    Embed.where(id:, holder_id: nil).update_all(holder_type: holder.class.polymorphic_name, holder_id: holder.id, updated_at: Time.current).positive? && reload
  end

  def sweep_unclaimed = with_lock { destroy! if holder_id.nil? }

  # The site is asked again when its holder is saved, at most once a day.
  def check_again_if_old = (FetchJob.perform_later(self) if checked_at.nil? || checked_at < CHECKED_FOR.ago)

  def learned!(title:)
    update!(title: title.presence || self.title, state: "ready", checked_at: Time.current)
    refresh_holder
  end

  # The title and thumbnail it had stay.
  def lost!(state)
    update!(state:, checked_at: Time.current)
    refresh_holder
  end

  # The thumbnail is for whoever sees the embed, and nobody uploaded it.
  def stored_file_visible_to?(user, _stored_file) = visible_to?(user)
  def stored_file_original_for?(_user, _stored_file) = false
  def stored_file_owner(_stored_file) = nil

  # A page shows the holder, never an embed by itself.
  def refreshed_for_stored_files = holder

  def attachable_content_type = CONTENT_TYPE
  def attachable_plain_text_representation(_caption = nil) = "[#{title.presence || provider_label}: #{page_url}]"
  def to_editor_content_attachment_partial_path = "embeds/editor_embed"

  private

  def refresh_holder
    broadcast_refresh_to(holder) if holder
  rescue StandardError => error
    Rails.logger.error("Broadcast failed for Embed##{id}: #{error.class}: #{error.message}")
  end
end
