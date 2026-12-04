module Moderation
  # The audit log as one admin reads it: Moderation::Log's routed rows, with admins' changes to people's place here
  # and to the community. Leaving on one's own isn't an admin's act. See /docs/developer/moderation.
  class AuditLog
    MEMBERSHIP_ACTIONS = %w[membership.updated membership.removed_for_cause membership.memories_cleared].freeze
    MEMBERSHIP_CHANGES = %w[role preset discarded_at].freeze

    def initialize(workspace, admin)
      @workspace = workspace
      @admin = admin
    end

    def entries
      (Log.new(@workspace, @admin).entries + membership_rows + workspace_rows).sort_by { |row| [ row.created_at, row.id ] }.reverse
    end

    private

    def membership_rows
      ActivityLog.where(workspace: @workspace, trackable_type: "Membership", action: MEMBERSHIP_ACTIONS)
        .includes(trackable: :user).select { |row| row.trackable && membership_change?(row) }
    end

    def workspace_rows
      ActivityLog.where(workspace: @workspace, trackable_type: "Workspace", action: "workspace.updated")
        .select { |row| changes_of(row).key?("archived_at") }
    end

    def membership_change?(row)
      return true unless row.action == "membership.updated"

      changes_of(row).keys.intersect?(MEMBERSHIP_CHANGES) && row.display_action != "membership.left"
    end

    def changes_of(row) = row.metadata.to_h.fetch("changes", {}).to_h
  end
end
