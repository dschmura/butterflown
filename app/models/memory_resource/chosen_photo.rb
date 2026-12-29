class MemoryResource < ApplicationRecord
  # A photo its contributor already has, used here by naming it (photo_id) rather than uploading it again: this part
  # takes its words and holds the same stored files. See /docs/developer/memories.
  module ChosenPhoto
    extend ActiveSupport::Concern

    included do
      before_validation :take_what_the_photo_has, on: :create, if: :chosen_photo?
      validate :chosen_from_their_own, on: :create, if: :chosen_photo?
      validate :description_kept_where_needed, if: -> { chosen_photo? || (photo_id && will_save_change_to_alt_text?) }
    end

    class_methods do
      # Two in one save, neither there yet for the other to find.
      def photo_twice?(parts) = parts.select(&:chosen_photo?).map(&:photo_id).then { |ids| ids.uniq.size < ids.size }
    end

    # Not one being added, which has no record of its own until it is saved.
    def chosen_photo? = new_record? && photo_id.present?

    private

    # Words typed with it stand; those not sent are the photo's own.
    def take_what_the_photo_has
      return unless theirs?(owned_photo)

      OwnedPhoto::COPIED.each { |ours, its| self[ours] = owned_photo[its] if self[ours].nil? }
    end

    # Someone else's is answered as one deleted meanwhile, so an id never says whose it is.
    def chosen_from_their_own
      return errors.add(:photo, :not_in_your_photos) unless theirs?(owned_photo) && attachment_changes.empty?

      errors.add(:photo, :already_here) if memory&.persisted? && MemoryResource.exists?(memory_id: memory_id, photo_id: photo_id)
    end

    def theirs?(photo) = photo.present? && photo.owner_id == contributor_id && photo.ready_to_serve?

    # It is one description, so taking it off here would take it off where the photo is shown to others.
    def description_kept_where_needed
      return if alt_text.present? || !theirs?(owned_photo)

      errors.add(:alt_text, :needed_elsewhere) if owned_photo.changeable_uses(except: self).any?(&:description_needed?)
    end
  end
end
