# What a model holding stored files answers about them: who owns one, who sees it, who gets its original.
# The defaults query the holder's own records, never Current. See /docs/developer/stored-files.
module HoldsFiles
  extend ActiveSupport::Concern

  class WrongKind < StandardError; end

  included do
    has_many :stored_files, as: :holder, dependent: :destroy
    class_attribute :one_file_slots, instance_writer: false, default: []
  end

  class_methods do
    # One file in a named slot, e.g. `holds_file :recording, kinds: %i[audio video]`; a replacement waits to be ready.
    def holds_file(slot, kinds:)
      slot = slot.to_s
      kinds = kinds.map(&:to_sym).freeze
      self.one_file_slots += [ slot ]
      define_singleton_method(:"#{slot}_kinds") { kinds }
      define_method(:"#{slot}_file") { held_file(slot) }
      define_method(:"replace_#{slot}!") { |upload:, uploader:| replace_held_file!(slot, kinds, upload:, uploader:) }
    end
  end

  def holds_one_file_in?(slot) = one_file_slots.include?(slot)

  def stored_file_owner(stored_file) = stored_file.uploader

  def stored_file_visible_to?(user, stored_file) = user == stored_file_owner(stored_file)

  def stored_file_original_for?(user, stored_file) = user == stored_file_owner(stored_file)

  # Whether everyone sees the file cut to its owner's crop: avatars and logos.
  def stored_file_cropped?(_stored_file) = false

  # A holder's own lower limits, e.g. { image: { size: 5.megabytes } }.
  def stored_file_limits = {}

  # Whether its workspace's own file limits govern its files; avatars and logos keep the app's.
  def workspace_file_limits_apply? = false

  private

  # The newest ready file, so a replacement still processing never hides the one shown.
  def held_file(slot)
    held = stored_files.where(slot:, parent_id: nil).order(id: :desc)
    held.find_by(state: "ready") || held.first
  end

  # Kind by the bytes, never a declared type; a holder that has a workspace puts the file in it.
  def replace_held_file!(slot, kinds, upload:, uploader:)
    kind = StoredFile.kind_of_bytes(upload)
    raise WrongKind, "the #{slot} slot takes #{kinds.join(", ")}, not #{kind || "these bytes"}" unless kind&.to_sym.in?(kinds)

    stored_files.create!(uploader:, workspace: try(:workspace), kind:, slot:, state: "processing", upload: { io: upload, filename: "upload" })
                .tap { |stored_file| StoredFile::ProcessJob.perform_later(stored_file, stored_file.revision) }
  end
end
