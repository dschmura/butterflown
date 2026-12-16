# What a model holding stored files answers about them: who owns one, who sees it, who gets its original, who may copy it.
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
      raise ArgumentError, "#{name} already holds a file in #{slot}" if one_file_slots.include?(slot)

      kinds = kinds.map(&:to_sym).freeze
      self.one_file_slots += [ slot ]
      define_singleton_method(:"#{slot}_kinds") { kinds }
      define_method(:"#{slot}_file") { held_file(slot) }
      define_method(:"replace_#{slot}!") { |upload:, uploader:| replace_held_file!(slot, kinds, upload:, uploader:) }
    end
  end

  def holds_one_file_in?(slot) = one_file_slots.include?(slot.to_s)

  def stored_file_owner(stored_file) = stored_file.uploader

  def stored_file_visible_to?(user, stored_file) = user == stored_file_owner(stored_file)

  def stored_file_original_for?(user, stored_file) = user == stored_file_owner(stored_file)

  # Whether someone who sees the file may copy it into other writing; the writing checks that they see it.
  def stored_file_copyable_by?(_user, _stored_file) = false

  # Whether everyone sees the file cut to its owner's crop: avatars and logos.
  def stored_file_cropped?(_stored_file) = false

  # Whose pages are refreshed when a file changes state; a holder another record draws names that record.
  def refreshed_for_stored_files = self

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

  # Kind by the bytes, never a declared type.
  def replace_held_file!(slot, kinds, upload:, uploader:)
    kind = StoredFile.kind_of_type(StoredFile.content_type_of_bytes(upload))
    raise WrongKind, "the #{slot} slot takes #{kinds.join(", ")}, not #{kind || "these bytes"}" unless kind&.to_sym.in?(kinds)

    hold_sealed!(upload, uploader:, workspace: try(:workspace), kind:, slot:)
  end

  # Reset, since create_sealed! leaves the file out of an association already loaded.
  def hold_sealed!(upload, **attributes)
    stored_file = stored_files.create_sealed!(upload, state: "processing", **attributes)
    stored_files.reset
    StoredFile::ProcessJob.perform_later(stored_file, stored_file.revision)
    stored_file
  rescue StandardError
    stored_file&.release_unstored
    raise
  end
end
