class MemoryResource < ApplicationRecord
  # Who may see a resource: whoever sees its memory, less what moderation took away.
  # See /docs/developer/moderation.
  module Visibility
    extend ActiveSupport::Concern

    NOT_HIDDEN = "memory_resources.hidden_at IS NULL OR memory_resources.contributor_id = :viewer".freeze

    # "Hide for me", on its own, ticked on a removal request, or on its whole memory, until they take it off.
    NOT_HIDDEN_FOR_ME = <<~SQL.squish
      NOT EXISTS (SELECT 1 FROM personal_hides
                  WHERE personal_hides.user_id = :viewer
                    AND (personal_hides.memory_resource_id = memory_resources.id
                         OR personal_hides.memory_id = memory_resources.memory_id))
    SQL

    # A writer keeps their own written reflection, and the files beside it, when the memory is withdrawn or deleted, or its author
    # blocks them, but not the original: while they are a member, in an open community.
    OWN_REFLECTION = <<~SQL.squish
      memory_resources.contributor_id = :viewer
      AND memory_resources.kind IN ('written_reflection', 'file')
      AND EXISTS (SELECT 1 FROM memories
                  WHERE memories.id = memory_resources.memory_id
                    AND #{Memory::Visibility::OPEN_COMMUNITY}
                    AND #{Memory::Visibility::VIEWER_IS_A_MEMBER})
    SQL

    # Someone removed for cause: their reflections on others' memories are hidden, like their memories.
    # Their own resources on their memories follow the memory's rule, anonymous ones included.
    CONTRIBUTOR_NOT_REMOVED_FOR_CAUSE = <<~SQL.squish
      NOT EXISTS (SELECT 1 FROM memberships JOIN memories ON memories.id = memory_resources.memory_id
                  WHERE memberships.workspace_id = memories.workspace_id
                    AND memberships.user_id = memory_resources.contributor_id
                    AND memberships.user_id <> memories.author_id
                    AND memberships.departure = 'removed_for_cause')
    SQL

    included do
      # Nullified, not deleted: what was asked and answered stays on the admins' record.
      has_many :removal_requests, dependent: :nullify
      has_many :flags, as: :flaggable, dependent: :nullify
      has_many :personal_hides, dependent: :delete_all

      # counting_hidden_for_me: what they hid for themselves still counts, to ask about it or take the hide off.
      scope :visible_to, ->(user, counting_hidden_for_me: false) {
        next none if user.nil?

        within_reach = where(memory_id: Memory.visible_to(user, counting_hidden_for_me: true)).or(where(OWN_REFLECTION, viewer: user.id))
          .where(NOT_HIDDEN, viewer: user.id)
          .where(CONTRIBUTOR_NOT_REMOVED_FOR_CAUSE)
        counting_hidden_for_me ? within_reach : within_reach.where(NOT_HIDDEN_FOR_ME, viewer: user.id)
      }
    end

    def hide_for!(user) = personal_hides.find_or_create_by!(user: user)

    def show_again_to!(user) = personal_hides.where(user: user).delete_all

    def hide! = update!(hidden_at: hidden_at || Time.current)

    # Back in sight only when nothing still hides it: a "removed" answer, a flag acted on, or an
    # open request or flag whose urgent hide is still in force.
    def bring_back!
      update!(hidden_at: nil) unless still_hidden_by_moderation?
    end

    def hidden? = hidden_at.present?

    def removal_requested_for?(user)
      removal_requests.open.any? { |request| request.shown_to?(user) }
    end

    private

    def still_hidden_by_moderation?
      removal_requests.outcome_removed.exists? || removal_requests.open.where.not(hid_at: nil).exists? || Flag.hiding(self).exists?
    end
  end
end
