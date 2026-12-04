module Workspaces
  module Members
    # Removing someone for cause, with a reason kept for the admins. Only an admin brings them back, not an
    # invitation, and their memories may then be cleared. Membership#remove_for_cause! holds the rules.
    class RemovalForCausesController < ApplicationController
      include WorkspaceScoped
      include MemberAdmin

      limits_changes only: :create
      routed_like_an_item

      def new
        authorize @membership, :remove_for_cause?
      end

      def create
        authorize @membership, :remove_for_cause?
        reason = params.dig(:removal, :removal_reason).to_s.strip
        return ask_for_a_reason if reason.blank?

        @membership.remove_for_cause!(by: Current.user, reason: reason)
        redirect_to record_page, notice: t(".removed", name: @membership.user.full_name)
      end

      private

      def ask_for_a_reason
        @membership.errors.add(:removal_reason, :blank)
        render :new, status: :unprocessable_content
      end
    end
  end
end
