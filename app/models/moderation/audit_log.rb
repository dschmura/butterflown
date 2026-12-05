module Moderation
  # The audit log as one admin reads it, a page at a time, newest first: moderation rows routed like their items, and
  # admins' changes to a member's place routed like an item about that member. See /docs/developer/moderation.
  class AuditLog
    MEMBERSHIP_ACTIONS = %w[membership.updated membership.removed_for_cause membership.memories_cleared].freeze
    MEMBERSHIP_CHANGES = %w[role preset discarded_at].freeze
    PAGE = 50
    BATCH = 100

    # `older` is the last row shown when more lie beyond it, for the next page to start after; never a count.
    Page = Data.define(:entries, :older)

    def initialize(workspace, admin, routing: Routing.new(workspace))
      @workspace = workspace
      @admin = admin
      @routing = routing
    end

    # Read from the database a batch at a time until a page is full, so a long log is never loaded whole.
    def page(after: nil, size: PAGE)
      shown = []
      cursor = after && ActivityLog.find_by(id: after, workspace: @workspace)
      loop do
        batch = preloaded(rows_before(cursor).limit(BATCH).to_a)
        shown.concat(batch.select { |row| shown?(row) })
        break if shown.size > size || batch.size < BATCH

        cursor = batch.last
      end
      Page.new(entries: shown.first(size), older: (shown[size - 1] if shown.size > size))
    end

    private

    def rows_before(cursor)
      rows = ActivityLog.where(workspace: @workspace).merge(
        ActivityLog.where(trackable_type: Log::TRACKABLES)
          .or(ActivityLog.where(trackable_type: "Membership", action: MEMBERSHIP_ACTIONS))
          .or(ActivityLog.where(trackable_type: "Workspace", action: "workspace.updated"))
      ).order(created_at: :desc, id: :desc)
      return rows unless cursor

      rows.where("activity_logs.created_at < :at OR (activity_logs.created_at = :at AND activity_logs.id < :id)", at: cursor.created_at, id: cursor.id)
    end

    def preloaded(rows)
      ActiveRecord::Associations::Preloader.new(records: rows.reject { |row| row.trackable_type == "Workspace" }, associations: :trackable).call
      members = rows.select { |row| row.trackable_type == "Membership" }.filter_map(&:trackable)
      ActiveRecord::Associations::Preloader.new(records: members, associations: :user).call if members.any?
      rows
    end

    def shown?(row)
      case row.trackable_type
      when "Workspace" then changes_of(row).key?("archived_at")
      when "Membership" then row.trackable && membership_change?(row) && routed_about_member?(row.trackable.user_id)
      else row.trackable && @routing.routed_to?(@admin, involving: row.trackable.involved_ids(routing: @routing))
      end
    end

    # A change to someone's place is shown as an item about them would be: never to an admin with a block either way
    # with them while another admin is clear. Their own changes they always read.
    def routed_about_member?(member_id) = member_id == @admin.id || @routing.admins_for(involving: [ member_id ]).include?(@admin)

    def membership_change?(row)
      return true unless row.action == "membership.updated"

      changes_of(row).keys.intersect?(MEMBERSHIP_CHANGES) && row.display_action != "membership.left"
    end

    def changes_of(row) = row.metadata.to_h.fetch("changes", {}).to_h
  end
end
