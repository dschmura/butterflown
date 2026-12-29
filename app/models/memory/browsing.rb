class Memory
  # Finding memories by tag and by person, always inside what the viewer can already see.
  # See /docs/developer/tags.
  module Browsing
    extend ActiveSupport::Concern

    BLOCK_BETWEEN = <<~SQL.squish
      EXISTS (SELECT 1 FROM blocks
              WHERE ((blocks.blocker_id = :one AND blocks.blocked_id = :other)
                  OR (blocks.blocker_id = :other AND blocks.blocked_id = :one))
                AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere))
    SQL

    # An approved mention of them on a resource the viewer sees, that reads with their name: no block between
    # them and whoever mentioned them, or the memory's author. Asked once, not once a memory.
    NAMED_MENTION = <<~SQL.squish
      memories.id IN (
        SELECT memory_resources.memory_id FROM mentions
        JOIN memory_resources ON memory_resources.id = mentions.memory_resource_id
        JOIN memories AS named_on ON named_on.id = memory_resources.memory_id
        WHERE memory_resources.id IN (:visible_resources)
          AND mentions.mentioned_user_id = :person
          AND mentions.state = 'approved'
          AND NOT EXISTS (SELECT 1 FROM blocks
                          WHERE blocks.blocker_id IN (mentions.mentioned_by_id, named_on.author_id, :person)
                            AND blocks.blocked_id IN (mentions.mentioned_by_id, named_on.author_id, :person)
                            AND (blocks.blocker_id = :person OR blocks.blocked_id = :person)
                            AND (blocks.workspace_id = named_on.workspace_id OR blocks.everywhere)))
    SQL

    TAGGED = <<~SQL.squish
      EXISTS (SELECT 1 FROM taggings
              WHERE taggings.tag_id = :tag
                AND ((taggings.taggable_type = 'Memory' AND taggings.taggable_id = memories.id)
                  OR (taggings.taggable_type = 'MemoryResource' AND taggings.taggable_id IN (:visible_resources)
                      AND taggings.taggable_id IN (SELECT id FROM memory_resources WHERE memory_resources.memory_id = memories.id))))
    SQL

    class_methods do
      # Every tag asked for, and an approved, named mention of the person. Across a block between the viewer
      # and that person, either way, it finds nothing.
      def browse_for(viewer, tags: [], mentioning: nil)
        found = visible_to(viewer)
        resources = MemoryResource.visible_to(viewer).select(:id)
        tags.each { |tag| found = found.where(TAGGED, tag: tag.id, visible_resources: resources) }
        return found if mentioning.nil?

        found.where(NAMED_MENTION, person: mentioning.id, visible_resources: resources)
          .where.not(BLOCK_BETWEEN, one: viewer.id, other: mentioning.id)
      end

      # Shared by them or naming them, as the viewer's feed shows them; across a block either way, nothing, which
      # visible_to, hiding_authors_blocked_by and browse_for give between them. See /docs/developer/people.
      def featuring(person, viewer:)
        shared = visible_to(viewer).where(author_id: person.id, anonymous: false)
        named = browse_for(viewer, mentioning: person)
        visible_to(viewer).hiding_authors_blocked_by(viewer).where(id: shared.select(:id)).or(
          visible_to(viewer).hiding_authors_blocked_by(viewer).where(id: named.select(:id)))
      end
    end
  end
end
