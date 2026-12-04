module Moderation
  # One member's moderation record in one community, as one admin may read it: routed like the queue,
  # less what they posted anonymously, which would say who wrote it. See /docs/developer/moderation.
  class History
    UPHELD = %w[removed changed].freeze

    def initialize(membership, viewer:, routing: nil)
      @workspace = membership.workspace
      @person = membership.user
      @viewer = viewer
      @routing = routing || Routing.new(@workspace)
    end

    # Read from what each item kept, so it stays on the record after what it was about is gone.
    def flags_against = routed(Flag.where(workspace: @workspace, flagged_author: @person, anonymous: false))

    def upheld_requests
      routed(RemovalRequest.where(workspace: @workspace, resource_author: @person, anonymous: false, outcome: UPHELD))
    end

    def block_reports = routed(BlockReport.where(workspace: @workspace, reported: @person))

    def blocked_by_count
      Moderation.blocked_by_counts(@workspace)[@person.id] if @routing.routed_to?(@viewer, involving: [ @person ])
    end

    private

    def routed(items) = items.select { |item| @routing.routed_to?(@viewer, involving: item.involved_ids(routing: @routing)) }
  end
end
