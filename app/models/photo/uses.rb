class Photo < ApplicationRecord
  # The memories a photo is in. Its description, date and place are one across them; the caption, the cover, the order
  # and whether the date and place are shown belong to each. See /docs/developer/memories.
  module Uses
    extend ActiveSupport::Concern

    # Those its owner could still change themselves. Changing asks more than deleting does: they must see the memory too,
    # which someone who has left, or whose author blocked them, doesn't.
    def changeable_uses(except:)
      others = parts.where.not(id: except.id).includes(memory: :workspace)
      in_sight = Memory.visible_to(owner, counting_hidden_for_me: true).where(id: others.map(&:memory_id)).ids
      others.select { |part| in_sight.include?(part.memory_id) && free_to_change?(part) }
    end

    # A use they can't change now, held by moderation or out of their sight, keeps the words it had.
    def reword_other_uses(except:)
      others = changeable_uses(except: except)
      MemoryResource.where(id: others.map(&:id)).update_all(alt_text: description, taken_on: taken_on, place: place) if others.any?
    end

    # The same way as it was last framed. One they can't change now keeps its own.
    def frame_other_uses(except:)
      others = changeable_uses(except: except)
      MemoryResource.where(id: others.map(&:id)).update_all(framing: framing) if others.any?
    end

    private

    def deletable_by_owner?(part) = free_to_change?(part) && may_delete_in?(part.memory.workspace)

    # As the forms ask: a hold on the memory, or on any of their parts there, holds all of theirs.
    def free_to_change?(part)
      memory = part.memory
      memory.workspace.accepts_new_memories? && !Flag.holding(memory).exists? &&
        MemoryResource.where(memory: memory, contributor_id: owner_id).where.not(hidden_at: nil).none?
    end

    # A member may; someone gone may for as long as their exit page is open, unless removed for cause.
    def may_delete_in?(community)
      membership = community.memberships.find_by(user_id: owner_id)
      return false if membership.nil? || membership.departure_removed_for_cause?

      membership.discarded_at.nil? || membership.discarded_at > Memory::LeftBehind::HELD_FOR.ago
    end
  end
end
