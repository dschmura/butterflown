module Moderation
  # What one admin has to handle in one community: items routed to them, and requests or flags about
  # what they wrote, which they see but can't act on. See /docs/developer/moderation.
  class Queue
    REVEALS_SHOWN_FOR = 30.days

    # A count, never the names of who blocked; their membership here, for their record.
    Signal = Data.define(:person, :count, :membership)

    def initialize(workspace, admin)
      @workspace = workspace
      @admin = admin
      @routing = Routing.new(workspace)
    end

    # A request sent only to the author isn't the admins' to see until it is taken to them.
    def removal_requests
      @removal_requests ||= shown(RemovalRequest.where(workspace: @workspace, recipients: "admins").open.order(:due_at, :id),
        &:resource_author_id)
    end

    def flags
      @flags ||= shown(Flag.where(workspace: @workspace).open.order(:created_at, :id), &:flagged_author_id)
    end

    # Never shown to the admin it is about: they are never told who blocked them.
    def block_reports
      @block_reports ||= BlockReport.where(workspace: @workspace).open.order(:created_at, :id).select { |report| routed?(report) }
    end

    def actionable?(item) = routed?(item)

    # Reveals by the other admins, as each would be routed, so a reveal is never one admin's secret.
    # An operator's reveal is never shown here.
    def reveals
      @reveals ||= AuthorReveal.where(workspace: @workspace, by_operator: false, created_at: REVEALS_SHOWN_FOR.ago..)
        .where.not(revealed_by: @admin).order(created_at: :desc)
        .select { |reveal| @routing.routed_to?(@admin, involving: reveal.involved_ids(routing: @routing)) }
    end

    # Routed like any item about that person, so never shown to the admin it is about.
    def block_signals
      @block_signals ||= begin
        counts = Moderation.blocked_by_counts(@workspace)
        @workspace.memberships.kept.where(user_id: counts.keys).includes(:user).order(:user_id).filter_map do |membership|
          next unless @routing.admins_for(involving: [ membership.user_id ]).include?(@admin)

          Signal.new(person: membership.user, count: counts[membership.user_id], membership: membership)
        end
      end
    end

    def empty? = [ removal_requests, flags, block_reports, block_signals, reveals ].all?(&:empty?)

    # Everyone the page may name, read at once by id: who raised each item, whose it is, who revealed.
    def people
      @people ||= User.where(id: [ removal_requests, flags, block_reports ].flatten.flat_map { |item| item.involved_ids(routing: @routing) }
        .concat(reveals.map(&:revealed_by_id)).compact.uniq).index_by(&:id)
    end

    private

    def shown(items)
      items.select { |item| routed?(item) || (admin_here? && yield(item) == @admin.id) }
    end

    def routed?(item) = @routing.routed_to?(@admin, involving: item.involved_ids(routing: @routing))

    def admin_here?
      return @admin_here if defined?(@admin_here)

      @admin_here = @workspace.memberships.kept.find_by(user: @admin)&.admin? || false
    end
  end
end
