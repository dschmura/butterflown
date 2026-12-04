module Moderation
  # What admins did about moderation items in one community, as one admin may read it: each row routed
  # like its item. The only read of these rows; the community feed never shows them. See /docs/developer/moderation.
  class Log
    TRACKABLES = %w[RemovalRequest Flag BlockReport AuthorReveal OperatorIntervention].freeze

    def initialize(workspace, admin)
      @workspace = workspace
      @admin = admin
    end

    # A row whose item is gone is left out: nothing is left to route it by. An operator's reveal has
    # no community, so it is never here.
    def entries
      routing = Routing.new(@workspace)
      ActivityLog.where(workspace: @workspace, trackable_type: TRACKABLES).includes(:trackable)
        .order(created_at: :desc, id: :desc)
        .select { |row| row.trackable && routing.routed_to?(@admin, involving: row.trackable.involved_ids(routing: routing)) }
    end
  end
end
