class Photo < ApplicationRecord
  # Its owner's delete, for good: off every memory it is on, or nothing at all when one of them can't change now.
  # See /docs/developer/memories.
  module Deletion
    extend ActiveSupport::Concern

    # False, with the reason on base, when it stays.
    def delete_for_good
      with_lock do
        used = parts.includes(memory: :workspace).to_a
        reason = reason_to_stay(used)
        next errors.add(:base, reason) && false if reason

        used.each { |part| take_off(part) }
        # They are gone, and the photo won't go while it thinks it has any.
        parts.reset
        destroy!
        true
      end
    end

    private

    # Never says which memory, or why: one they can't open now could be another person's to explain.
    def reason_to_stay(used)
      return :in_a_memory_that_cannot_change unless used.all? { |part| changeable_by_owner?(part) }

      :all_there_is_in_a_memory if used.any? { |part| all_its_author_has?(part) }
    end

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

    # A memory keeps something of its author's until they delete it, as its form asks.
    def all_its_author_has?(part)
      memory = part.memory
      memory.author_id == owner_id && !memory.discarded? &&
        MemoryResource.where(memory: memory, contributor_id: owner_id).where("photo_id IS NULL OR photo_id <> ?", id).none?
    end

    # What is still open about it is settled first, as when a memory is purged. Read on its own, so its files go with it.
    def take_off(part)
      (Flag.open.where(flaggable: part).to_a + RemovalRequest.open.where(memory_resource: part).to_a).each(&:settle_by_removal!)
      MemoryResource.find(part.id).destroy!
    end
  end
end
