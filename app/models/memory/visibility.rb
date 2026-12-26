class Memory < ApplicationRecord
  # Who may see a memory. Every read goes through visible_to; a code-smell spec holds that line.
  # See /docs/developer/memory-visibility.
  module Visibility
    extend ActiveSupport::Concern

    OPEN_COMMUNITY = <<~SQL.squish
      EXISTS (SELECT 1 FROM workspaces
              WHERE workspaces.id = memories.workspace_id
                AND workspaces.discarded_at IS NULL
                AND workspaces.suspended_at IS NULL)
    SQL

    VIEWER_IS_A_MEMBER = <<~SQL.squish
      EXISTS (SELECT 1 FROM memberships
              WHERE memberships.workspace_id = memories.workspace_id
                AND memberships.user_id = :viewer
                AND memberships.discarded_at IS NULL)
    SQL

    AUTHORED = "memories.author_id = :viewer".freeze

    NAMED = <<~SQL.squish
      memories.visibility <> 'only_me'
      AND EXISTS (SELECT 1 FROM memory_accesses
                  WHERE memory_accesses.memory_id = memories.id
                    AND memory_accesses.user_id = :viewer)
    SQL

    REACHED_THROUGH_COMMUNITY = <<~SQL.squish
      memories.visibility = 'community'
      AND (memories.visible_to_guests
           OR EXISTS (SELECT 1 FROM memberships
                      JOIN roles ON roles.id = memberships.role_id
                      WHERE memberships.workspace_id = memories.workspace_id
                        AND memberships.user_id = :viewer
                        AND memberships.discarded_at IS NULL
                        AND roles.slug <> :guest))
    SQL

    # Only the author's mentions grant sight, like naming; anyone else's could hold an audience the author narrowed.
    MENTIONED = <<~SQL.squish
      memories.visibility <> 'only_me'
      AND EXISTS (SELECT 1 FROM mentions
                  JOIN memory_resources ON memory_resources.id = mentions.memory_resource_id
                  WHERE memory_resources.memory_id = memories.id
                    AND mentions.mentioned_user_id = :viewer
                    AND mentions.mentioned_by_id = memories.author_id)
    SQL

    # A block in the memory's community, or an everywhere block from anywhere, beats every grant.
    NOT_BLOCKED_BY_AUTHOR = <<~SQL.squish
      NOT EXISTS (SELECT 1 FROM blocks
                  WHERE blocks.blocker_id = memories.author_id
                    AND blocks.blocked_id = :viewer
                    AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere))
    SQL

    # Anonymous memories stay, or blocking someone and watching what vanishes would unmask them.
    AUTHOR_NOT_BLOCKED_BY_VIEWER = <<~SQL.squish
      memories.anonymous
      OR NOT EXISTS (SELECT 1 FROM blocks
                  WHERE blocks.blocker_id = :viewer
                    AND blocks.blocked_id = memories.author_id
                    AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere))
    SQL

    # Hidden from everyone, admins too, until an admin's invitation brings the author back. Anonymous
    # ones stay, or their vanishing would point at who wrote them.
    AUTHOR_NOT_REMOVED_FOR_CAUSE = <<~SQL.squish
      memories.anonymous
      OR NOT EXISTS (SELECT 1 FROM memberships
                  WHERE memberships.workspace_id = memories.workspace_id
                    AND memberships.user_id = memories.author_id
                    AND memberships.departure = 'removed_for_cause')
    SQL

    # "Hide for me" on the whole memory, until they take it off. Covers what is added under it later too.
    HIDDEN_FOR_ME = <<~SQL.squish
      EXISTS (SELECT 1 FROM personal_hides
              WHERE personal_hides.memory_id = memories.id
                AND personal_hides.user_id = :viewer)
    SQL

    # Any one grant is enough.
    GRANTS = [ AUTHORED, NAMED, MENTIONED, REACHED_THROUGH_COMMUNITY ].map { |grant| "(#{grant})" }.join(" OR ").freeze

    included do
      has_many :accesses, class_name: "MemoryAccess", dependent: :delete_all, autosave: true
      has_many :personal_hides, dependent: :delete_all

      # counting_hidden_for_me: what they hid for themselves still counts, to take the hide off, or when
      # someone else's step asks whether they could see it, which must not tell that they hid it.
      scope :visible_to, ->(user, counting_hidden_for_me: false) {
        next none if user.nil?

        found = kept
          .where(OPEN_COMMUNITY)
          .where(VIEWER_IS_A_MEMBER, viewer: user.id)
          .where(NOT_BLOCKED_BY_AUTHOR, viewer: user.id)
          .where(AUTHOR_NOT_REMOVED_FOR_CAUSE)
          .where(GRANTS, viewer: user.id, guest: Membership::Preset::GUEST_ROLE_SLUG)
        counting_hidden_for_me ? found : found.where.not(HIDDEN_FOR_ME, viewer: user.id)
      }

      # What they hid for themselves, for them to take off.
      scope :hidden_for, ->(user) {
        user ? visible_to(user, counting_hidden_for_me: true).where(HIDDEN_FOR_ME, viewer: user.id) : none
      }

      # For the blocker's feed only; elsewhere the blocked person's content is collapsed, not hidden.
      scope :hiding_authors_blocked_by, ->(user) {
        user ? where(AUTHOR_NOT_BLOCKED_BY_VIEWER, viewer: user.id) : all
      }
    end

    # The members its author named, who see it once it's shared, whoever its audience holds (MENTIONED).
    def named_by_author
      named = Mention.joins(:memory_resource).where(memory_resources: { memory_id: id }, mentioned_by_id: author_id)
      workspace.people_to_name(by: author).where(id: named.select(:mentioned_user_id))
    end

    def hide_for!(user) = personal_hides.find_or_create_by!(user: user)

    # Takes off only the whole-memory hide; a resource they hid on its own stays hidden.
    def show_again_to!(user) = personal_hides.where(user: user).delete_all
  end
end
