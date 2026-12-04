module Workspaces
  module Members
    # Deleting every memory someone removed for cause posted here, anonymous ones too, without listing which, so it
    # never points at who wrote an anonymous one. Membership#clear_memories_for_cause! holds the rules.
    class MemoryClearingsController < ApplicationController
      include WorkspaceScoped
      include MemberAdmin

      limits_changes only: :create

      def new
        authorize @membership, :clear_memories_for_cause?
      end

      def create
        authorize @membership, :clear_memories_for_cause?
        @membership.clear_memories_for_cause!(by: Current.user)
        redirect_to record_page, notice: t(".cleared", name: @membership.user.full_name)
      end
    end
  end
end
