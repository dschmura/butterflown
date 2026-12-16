class StoredFile < ApplicationRecord
  # A file's place and label in a set its holder declares with `holds_files`. See /docs/developer/stored-files.
  module InSet
    extend ActiveSupport::Concern

    class NotInSet < StandardError; end

    included do
      # Read and written in the INSERT's own transaction, which SQLite opens IMMEDIATE, so two uploads never take one place.
      before_create :take_last_place, if: :file_set
    end

    # Its holder's declaration of the set it is in; nil for a child, and for a file in no set.
    def file_set = (holder.class.file_sets[slot] if slot && parent_id.nil? && holder.is_a?(HoldsFiles))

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

    def take_last_place = self.position = (holder.files_in_set(slot).maximum(:position) || -1) + 1
  end
end
