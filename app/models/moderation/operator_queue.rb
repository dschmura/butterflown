module Moderation
  # What falls to the operators across every community: items every admin there is part of, the block
  # signal about an only admin, and reveals no other admin saw. See /docs/developer/moderation.
  class OperatorQueue
    Signal = Data.define(:workspace, :person, :count)

    def initialize(operator)
      @operator = operator
    end

    def removal_requests = handled(RemovalRequest.where(recipients: "admins").open)

    def flags = handled(Flag.open)

    def block_reports = handled(BlockReport.open)

    def block_signals
      return [] unless operator?

      Workspace.kept.flat_map do |workspace|
        Moderation.blocked_by_counts(workspace).filter_map do |person_id, count|
          person = User.find(person_id)
          Signal.new(workspace: workspace, person: person, count: count) if Moderation.admins_for(workspace, involving: [ person ]).empty?
        end
      end
    end

    def reveals
      return [] unless operator?

      AuthorReveal.where(created_at: Queue::REVEALS_SHOWN_FOR.ago..).order(created_at: :desc).select do |reveal|
        next false if reveal.involved.include?(@operator)

        reveal.by_operator? || (Moderation.admins_for(reveal.workspace, involving: reveal.involved) - [ reveal.revealed_by ]).empty?
      end
    end

    # Direct hides a community's only admin decided themselves, open or answered, for as long as reveals show.
    def only_admin_hides
      return [] unless operator?

      Flag.where(hidden_directly: true, created_at: Queue::REVEALS_SHOWN_FOR.ago..).order(created_at: :desc).select do |flag|
        flag.resolved_by_id == flag.flagger_id || (flag.open? && flag.decided_by_its_only_admin?)
      end
    end

    # Every intervention, reason and all, except in a community the operator belongs to; the admins'
    # log shows them without the reason.
    def interventions
      return [] unless operator?

      OperatorIntervention.where.not(workspace_id: @operator.memberships.kept.select(:workspace_id)).order(created_at: :desc).to_a
    end

    private

    def handled(items) = operator? ? items.select { |item| item.handled_by?(@operator) } : []

    def operator? = @operator&.operator?
  end
end
