# What a model holding stored files answers about them: who owns one, who sees it, who gets its original, who may copy it.
# The defaults query the holder's own records, never Current. See /docs/developer/stored-files.
module HoldsFiles
  extend ActiveSupport::Concern

  class WrongKind < StandardError; end

  # What a slot holding many files takes: the kinds, the labels its files may carry (any when nil), and how many (nil for no limit).
  FileSet = Data.define(:kinds, :labels, :limit)

  included do
    has_many :stored_files, as: :holder, inverse_of: :holder, dependent: :destroy
    class_attribute :one_file_slots, instance_writer: false, default: []
    class_attribute :file_sets, instance_writer: false, default: {}.freeze
  end

  class_methods do
    # One file in a named slot, e.g. `holds_file :recording, kinds: %i[audio video]`; a replacement waits to be ready.
    def holds_file(slot, kinds:)
      slot = undeclared_slot(slot)
      kinds = kinds.map(&:to_sym).freeze
      self.one_file_slots += [ slot ]
      define_singleton_method(:"#{slot}_kinds") { kinds }
      define_method(:"#{slot}_file") { held_file(slot) }
      define_method(:"replace_#{slot}!") { |upload:, uploader:| replace_held_file!(slot, kinds, upload:, uploader:) }
    end

    # Many files in a named slot, in order, e.g. `holds_files :photos, kinds: %i[image], labels: %w[front back], limit: 12`.
    def holds_files(slot, kinds:, labels: nil, limit: nil)
      slot = undeclared_slot(slot)
      kinds = kinds.map(&:to_sym).freeze
      self.file_sets = file_sets.merge(slot => FileSet.new(kinds:, labels: labels&.map(&:to_s)&.freeze, limit:)).freeze
      define_singleton_method(:"#{slot}_kinds") { kinds }
      define_method(:"#{slot}_files") { files_in_set(slot) }
      define_method(:"add_to_#{slot}!") { |upload:, uploader:, label: nil| add_to_set!(slot, kinds, upload:, uploader:, label:) }
    end

    private

    def undeclared_slot(slot)
      slot.to_s.tap { raise ArgumentError, "#{name} already holds files in #{it}" if one_file_slots.include?(it) || file_sets.key?(it) }
    end
  end

  def holds_one_file_in?(slot) = one_file_slots.include?(slot.to_s)

  def holds_set_in?(slot) = file_sets.key?(slot.to_s)

  # Every file in a set, in its order and whatever its state; a reader's page draws the ready ones.
  def files_in_set(slot) = stored_files.where(slot:, parent_id: nil).order(:position, :id)

  # The same for the page that arranges them. Each uploader is read at once, or Bullet calls the preload unused where a holder's
  # own answer about who sees a file never asks for one.
  def arrangeable_files(slot) = files_in_set(slot).includes(:uploader).to_a.each(&:uploader)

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

  def replace_held_file!(slot, kinds, upload:, uploader:)
    hold_sealed!(upload, uploader:, workspace: try(:workspace), kind: kind_for_slot(slot, kinds, upload), slot:)
  end

  def add_to_set!(slot, kinds, upload:, uploader:, label:)
    hold_sealed!(upload, uploader:, workspace: try(:workspace), kind: kind_for_slot(slot, kinds, upload), slot:, label: label.presence&.to_s)
  end

  # Kind by the bytes, never a declared type.
  def kind_for_slot(slot, kinds, upload)
    kind = StoredFile.kind_of_type(StoredFile.content_type_of_bytes(upload))
    raise WrongKind, "the #{slot} slot takes #{kinds.join(", ")}, not #{kind || "these bytes"}" unless kind&.to_sym.in?(kinds)

    kind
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
