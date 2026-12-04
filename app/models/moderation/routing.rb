module Moderation
  # Who handles items in one community, from its admins and their blocks read once, so a page routing many items
  # reads them once; Moderation.admins_for and .handlers delegate here. See /docs/developer/moderation.
  class Routing
    def initialize(workspace)
      @workspace = workspace
    end

    def admins_for(involving:)
      involved_ids = ids_of(involving)
      apart = admins.reject { |admin| involved_ids.include?(admin.id) }
      clear = apart.reject { |admin| blocked_with?(admin.id, involved_ids) }
      clear.presence || apart
    end

    def handlers(involving:)
      involved_ids = ids_of(involving)
      admins_for(involving: involving).presence || operators.reject { |operator| involved_ids.include?(operator.id) }
    end

    def routed_to?(user, involving:) = handlers(involving: involving).include?(user)

    private

    # People or their ids: a page routing many items passes ids, so nobody is loaded to route them.
    def ids_of(involving) = involving.compact.map { |person| person.is_a?(User) ? person.id : person }

    def admins
      @admins ||= @workspace.memberships.kept.includes(:role, :user).select(&:admin?).map(&:user)
    end

    def operators = @operators ||= Moderation.operators

    def blocked_with?(admin_id, involved_ids) = involved_ids.any? { |id| pairs.include?([ admin_id, id ].sort) }

    # Every block, either way, between an admin and anyone, made here or for every community.
    def pairs
      @pairs ||= begin
        ids = admins.map(&:id)
        Block.where(blocker_id: ids).or(Block.where(blocked_id: ids)).merge(Block.covering(@workspace))
          .pluck(:blocker_id, :blocked_id).to_set { |pair| pair.sort }
      end
    end
  end
end
