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

    def admin_ids = admins.map(&:id)

    # Whether an admin acts on one member's place here: routed to them as an item about that member would be, and
    # not part of an open named item with them. Anonymous items don't count, or stepping aside would name an author.
    def acts_on_member?(admin, member_id)
      admins_for(involving: [ member_id ]).include?(admin) &&
        open_named_items_about(member_id).none? { |item| item.involved_ids(routing: self).include?(admin.id) }
    end

    private

    # People or their ids: a page routing many items passes ids, so nobody is loaded to route them.
    def ids_of(involving) = involving.compact.map { |person| person.is_a?(User) ? person.id : person }

    def admins
      @admins ||= @workspace.memberships.kept.includes(:role, :user).select(&:admin?).map(&:user)
    end

    def operators = @operators ||= Moderation.operators

    def open_named_items_about(id)
      here = { workspace_id: @workspace.id }
      Flag.open.where(here).where(anonymous: false).where("flagger_id = :id OR flagged_author_id = :id", id: id).to_a +
        RemovalRequest.open.where(here).where(anonymous: false).where("requester_id = :id OR resource_author_id = :id", id: id).to_a +
        BlockReport.open.where(here).where("reporter_id = :id OR reported_id = :id", id: id).to_a
    end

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
