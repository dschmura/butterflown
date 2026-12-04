module Workspaces
  module Members
    # Deleting every memory someone removed for cause posted here, anonymous ones too, without listing which, so it
    # never points at who wrote an anonymous one. It can't be undone, so the admin ticks that they understand.
    class MemoryClearingsController < ApplicationController
      include WorkspaceScoped
      include MemberAdmin

      limits_changes only: :create
      routed_like_an_item

      def new
        authorize @membership, :clear_memories_for_cause?
      end

      def create
        authorize @membership, :clear_memories_for_cause?
        return ask_to_understand unless params.dig(:clearing, :understood) == "1"

        @membership.clear_memories_for_cause!(by: Current.user)
        redirect_to record_page, notice: t(".cleared", name: @membership.user.full_name)
      end

      private

      def ask_to_understand
        @membership.errors.add(:understood, :accepted)
        render :new, status: :unprocessable_content
      end
    end
  end
end
