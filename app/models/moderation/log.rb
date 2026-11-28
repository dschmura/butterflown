module Moderation
  # What admins did about moderation items in one community, as one admin may read it: each row routed
  # like its item. The only read of these rows; the community feed never shows them. See /docs/developer/moderation.
  class Log
    TRACKABLES = %w[RemovalRequest Flag BlockReport AuthorReveal].freeze

    def initialize(workspace, admin)
      @workspace = workspace
      @admin = admin
    end

    # A row whose item is gone is left out: nothing is left to route it by. So is an operator's reveal,
    # which would tell a sole admin who wrote the memory that they had been revealed.
    def entries
      ActivityLog.where(workspace: @workspace, trackable_type: TRACKABLES).includes(:trackable)
        .order(created_at: :desc, id: :desc)
        .select { |row| row.trackable && !operators_only?(row.trackable) && Moderation.routed_to?(@admin, @workspace, involving: row.trackable.involved) }
    end

    private

    def operators_only?(trackable) = trackable.is_a?(AuthorReveal) && trackable.by_operator?
  end
end
