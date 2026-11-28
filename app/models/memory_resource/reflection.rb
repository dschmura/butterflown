class MemoryResource < ApplicationRecord
  # Reflections as items of their own: found by tag and by person on the reflection itself, and never
  # wider than the memory each is on. See /docs/developer/memories.
  module Reflection
    extend ActiveSupport::Concern

    REFLECTIONS = <<~SQL.squish
      memory_resources.kind = 'written_reflection'
      AND memory_resources.contributor_id <> (SELECT memories.author_id FROM memories WHERE memories.id = memory_resources.memory_id)
    SQL

    TAGGED = <<~SQL.squish
      EXISTS (SELECT 1 FROM taggings
              WHERE taggings.tag_id = :tag AND taggings.taggable_type = 'MemoryResource'
                AND taggings.taggable_id = memory_resources.id)
    SQL

    # Approved, and reading with their name: no block between them and whoever mentioned them, or the memory's author.
    NAMED_MENTION = <<~SQL.squish
      EXISTS (SELECT 1 FROM mentions
              JOIN memories ON memories.id = memory_resources.memory_id
              WHERE mentions.memory_resource_id = memory_resources.id
                AND mentions.mentioned_user_id = :person
                AND mentions.state = 'approved'
                AND NOT EXISTS (SELECT 1 FROM blocks
                                WHERE blocks.blocker_id IN (mentions.mentioned_by_id, memories.author_id, :person)
                                  AND blocks.blocked_id IN (mentions.mentioned_by_id, memories.author_id, :person)
                                  AND (blocks.blocker_id = :person OR blocks.blocked_id = :person)
                                  AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere)))
    SQL

    VIEWER_BLOCK = <<~SQL.squish
      EXISTS (SELECT 1 FROM blocks JOIN memories ON memories.id = memory_resources.memory_id
              WHERE ((blocks.blocker_id = :viewer AND blocks.blocked_id = :person)
                  OR (blocks.blocker_id = :person AND blocks.blocked_id = :viewer))
                AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere))
    SQL

    included do
      # Destroyed one by one, so the flags on them are nullified like any comment's.
      has_many :comments, as: :commentable, dependent: :destroy
    end

    # A former member's own reflections on others' memories, to download for 90 days, as their memories are.
    # Only a membership that has ended has a discarded_at to compare.
    ON_EXIT_PAGE = <<~SQL.squish
      EXISTS (SELECT 1 FROM memberships JOIN memories ON memories.id = memory_resources.memory_id
              WHERE memberships.workspace_id = memories.workspace_id
                AND memberships.user_id = :writer
                AND memberships.discarded_at > :cutoff
                AND #{Memory::Visibility::OPEN_COMMUNITY})
    SQL

    class_methods do
      def on_exit_page_of(user, now: Time.current)
        where(contributor_id: user.id).where(REFLECTIONS).where(ON_EXIT_PAGE, writer: user.id, cutoff: now - Memory::LeftBehind::HELD_FOR)
      end

      # The reflections the viewer can see, with every tag asked for and a named mention of the person on each.
      def reflections_for(viewer, tags: [], mentioning: nil)
        found = visible_to(viewer).where(REFLECTIONS)
        tags.each { |tag| found = found.where(TAGGED, tag: tag.id) }
        return found if mentioning.nil?

        found.where(NAMED_MENTION, person: mentioning.id).where.not(VIEWER_BLOCK, viewer: viewer.id, person: mentioning.id)
      end
    end
  end
end
