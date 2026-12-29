class Photo < ApplicationRecord
  # The memories a photo is in. Its description, date and place are one across them; the caption, the cover, the order
  # and whether the date and place are shown belong to each. See /docs/developer/memories.
  module Uses
    extend ActiveSupport::Concern

    # Those its owner could still change themselves.
    def changeable_uses(except:) = parts.where.not(id: except.id).includes(memory: :workspace).select { |part| changeable_by_owner?(part) }

    # A use they can't change now, held by moderation or left behind, keeps the words it had.
    def reword_other_uses(except:)
      others = changeable_uses(except: except)
      MemoryResource.where(id: others.map(&:id)).update_all(alt_text: description, taken_on: taken_on, place: place) if others.any?
    end

    private

    def changeable_by_owner?(part)
      memory = part.memory
      memory.workspace.accepts_new_memories? && part.hidden_at.nil? && !Flag.holding(memory).exists? && may_delete_in?(memory.workspace)
    end

    # A member may; someone gone may for as long as their exit page is open, unless removed for cause.
    def may_delete_in?(community)
      membership = community.memberships.find_by(user_id: owner_id)
      return false if membership.nil? || membership.departure_removed_for_cause?

      membership.discarded_at.nil? || membership.discarded_at > Memory::LeftBehind::HELD_FOR.ago
    end
  end
end
