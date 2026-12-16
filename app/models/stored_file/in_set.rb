class StoredFile < ApplicationRecord
  # A file's place and label in a set its holder declares with `holds_files`. See /docs/developer/stored-files.
  module InSet
    extend ActiveSupport::Concern

    class NotInSet < StandardError; end

    included do
      # Both read and written in the INSERT's own transaction, which SQLite opens IMMEDIATE, so two uploads never take one place.
      validate :room_in_set, on: :create, if: :file_set
      before_create :take_last_place, if: :file_set
      # A label the holder has since dropped stays on the files that have it.
      validate :label_known_to_set, if: -> { label_changed? && file_set }
    end

    # Its holder's declaration of the set it is in; nil for a child, and for a file in no set.
    def file_set = (holder.class.file_sets[slot] if slot && parent_id.nil? && holder.is_a?(HoldsFiles))

    def set_refused? = errors.of_kind?(:base, :set_full) || errors.of_kind?(:base, :label_unknown)

    # To a place counted from 0; one past either end is that end. The caller decides who may, as for any holding verb.
    def move_to!(place)
      raise NotInSet, "stored file #{id} is in no set" unless file_set

      transaction do
        ids = holder.files_in_set(slot).ids - [ id ]
        ids.insert(place.clamp(0, ids.size), id)
        ids.each_with_index { |moved, position| StoredFile.where(id: moved).where("position IS NOT ?", position).update_all(position:) }
      end
      reload
    end

    private

    def room_in_set
      limit = file_set.limit
      errors.add(:base, :set_full, count: limit) if limit && holder.files_in_set(slot).count >= limit
    end

    def label_known_to_set
      errors.add(:base, :label_unknown) unless label.nil? || file_set.labels.nil? || label.in?(file_set.labels)
    end

    def take_last_place = self.position = (holder.files_in_set(slot).maximum(:position) || -1) + 1
  end
end
