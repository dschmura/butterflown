class StoredFile < ApplicationRecord
  # A stored file's holder says who owns it and who may see it. See /docs/developer/stored-files.
  UPLOAD_CONTENT_TYPES = (ApplicationRecord::IMAGE_CONTENT_TYPES + %w[application/pdf image/svg+xml]).freeze
  FILE_CONTENT_TYPES = %w[image/jpeg image/png application/pdf].freeze
  # Room over the 50 MB cap for the nonce and tag the sealer adds.
  ORIGINAL_SIZE = 50.megabytes + 1.kilobyte

  include Processing

  class NotOwner < StandardError; end

  belongs_to :workspace, optional: true
  belongs_to :holder, polymorphic: true, optional: true
  belongs_to :uploader, class_name: "User"

  has_one_attached :upload
  has_one_attached :file
  has_one_attached :original

  serialize :details, coder: JSON
  encrypts :details, :description

  validates :upload, content_type: UPLOAD_CONTENT_TYPES, size: { less_than: 50.megabytes }
  validates :file, content_type: FILE_CONTENT_TYPES, size: { less_than: 50.megabytes }
  validates :original, content_type: %w[application/octet-stream], size: { less_than: ORIGINAL_SIZE }

  def owner = holder ? holder.stored_file_owner(self) : uploader

  def visible_to?(user) = holder ? holder.stored_file_visible_to?(user, self) : user == uploader

  def original_for?(user) = holder ? holder.stored_file_original_for?(user, self) : user == uploader

  def shown_details_hash = details.to_h.slice(*shown_details)

  def show_detail!(field, by:) = update!(shown_details: (shown_details | [ known_detail!(field, by) ]))

  def hide_detail!(field, by:) = update!(shown_details: shown_details - [ known_detail!(field, by) ])

  private

  def known_detail!(field, by)
    raise NotOwner unless by == owner
    raise ArgumentError, "unknown detail #{field.inspect}" unless Details::FIELDS.include?(field)

    field
  end
end
