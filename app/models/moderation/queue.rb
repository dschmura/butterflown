module Moderation
  # What one admin has to handle in one community: items routed to them, and requests or flags about
  # what they wrote, which they see but can't act on. See /docs/developer/moderation.
  class Queue
    REVEALS_SHOWN_FOR = 30.days

    # A count, never the names of who blocked.
    Signal = Data.define(:person, :count)

    def initialize(workspace, admin)
      @workspace = workspace
      @admin = admin
    end

    # A request sent only to the author isn't the admins' to see until it is taken to them.
    def removal_requests
      shown(RemovalRequest.where(workspace: @workspace, recipients: "admins").open) { |request| request.resource_author_id }
    end

    def flags = shown(Flag.where(workspace: @workspace).open, &:flagged_author_id)

    # Never shown to the admin it is about: they are never told who blocked them.
    def block_reports = BlockReport.where(workspace: @workspace).open.select { |report| report.handled_by?(@admin) }

    def actionable?(item) = item.handled_by?(@admin)

    # Reveals by the other admins, as each would be routed, so a reveal is never one admin's secret.
    # An operator's reveal is never shown here.
    def reveals
      AuthorReveal.where(workspace: @workspace, by_operator: false, created_at: REVEALS_SHOWN_FOR.ago..).where.not(revealed_by: @admin)
        .order(created_at: :desc).select { |reveal| Moderation.routed_to?(@admin, @workspace, involving: reveal.involved) }
    end

    # Routed like any item about that person, so never shown to the admin it is about.
    def block_signals
      Moderation.blocked_by_counts(@workspace).filter_map do |person_id, count|
        person = User.find(person_id)
        Signal.new(person: person, count: count) if Moderation.admins_for(@workspace, involving: [ person ]).include?(@admin)
      end
    end

    private

    def shown(items)
      items.select { |item| item.handled_by?(@admin) || (admin_here? && yield(item) == @admin.id) }
    end

    def admin_here? = @workspace.memberships.kept.find_by(user: @admin)&.admin?
  end
end
