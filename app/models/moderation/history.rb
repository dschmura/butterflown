module Moderation
  # One member's moderation record in one community, as one admin may read it: routed like the queue,
  # less what they posted anonymously, which would say who wrote it. See /docs/developer/moderation.
  class History
    UPHELD = %w[removed changed].freeze

    def initialize(membership, viewer:)
      @workspace = membership.workspace
      @person = membership.user
      @viewer = viewer
    end

    # Read from what the flag kept, so a flag stays on the record after what it flagged is gone.
    def flags_against = routed(Flag.where(workspace: @workspace, flagged_author: @person, anonymous: false))

    def upheld_requests
      routed(RemovalRequest.where(workspace: @workspace, memory_resource_id: named_resources, outcome: UPHELD))
    end

    def block_reports = routed(BlockReport.where(workspace: @workspace, reported: @person))

    def blocked_by_count
      Moderation.blocked_by_counts(@workspace)[@person.id] if Moderation.routed_to?(@viewer, @workspace, involving: [ @person ])
    end

    private

    def routed(items) = items.select { |item| Moderation.routed_to?(@viewer, @workspace, involving: item.involved) }

    # Their own resources on anonymous memories are anonymous; their perspectives on others' are not.
    def named_resources
      MemoryResource.joins(:memory).where(contributor: @person, memories: { workspace_id: @workspace.id })
        .where("memories.anonymous = FALSE OR memories.author_id <> memory_resources.contributor_id").select(:id)
    end
  end
end
