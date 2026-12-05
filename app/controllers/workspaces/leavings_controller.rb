module Workspaces
  # Leaving a community: what happens to what you shared, the choice to take your name off it, and where your own
  # memories wait for 90 days. A community's only owner is shown why they can't go yet. See /docs/developer/leaving.
  class LeavingsController < ApplicationController
    include WorkspaceScoped

    LEAVES_AN_HOUR = 10

    rate_limit to: LEAVES_AN_HOUR, within: 1.hour, only: :create, name: "leavings", by: -> { Current.user.id },
      with: -> { redirect_to new_workspace_leaving_path(params[:workspace_slug]), alert: t("workspaces.leavings.rate_limited") }

    before_action :set_membership

    def new
      authorize @membership, :leave?
    end

    def create
      authorize @membership, :leave?
      @membership.leave!(remove_name: params.dig(:leaving, :remove_name) == "1")
      redirect_to exit_path(@workspace), notice: t(".left", community: @workspace.name)
    rescue Membership::LastOwner
      render :new, status: :unprocessable_content
    end

    private

    def set_membership
      @membership = @workspace.memberships.kept.find_by!(user: Current.user)
    end
  end
end
