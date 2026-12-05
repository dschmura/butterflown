module Workspaces
  # A new member's first steps, one page each. Each form names its step, so a stale or replayed form
  # can't skip the code of conduct. See /docs/developer/joining.
  class JoiningsController < ApplicationController
    include WorkspaceScoped
    skip_before_action :require_finished_joining

    before_action :set_membership

    def show
      authorize @membership, :join?
      return redirect_to(workspace_path(@workspace)) unless @membership.joining?

      render_step
    end

    def update
      authorize @membership, :join?
      return redirect_to(workspace_path(@workspace)) unless @membership.joining?
      return redirect_to(workspace_joining_path(@workspace)) unless params[:step] == @membership.joining_step

      case @membership.joining_step
      when "welcome" then @membership.welcomed!
      when "guidelines"
        return refuse_without_agreeing unless params[:agree] == "1"

        @membership.accept_guidelines!
      when "mentions" then @membership.choose_mention_setting!(params[:mention_setting].to_s)
      when "profile" then return finish_profile
      end
      redirect_to workspace_joining_path(@workspace)
    rescue Membership::Joining::OutOfStep, Membership::Joining::UnknownMentionSetting
      redirect_to workspace_joining_path(@workspace)
    end

    private

    def set_membership
      @membership = @workspace.memberships.kept.find_by!(user: Current.user)
    end

    def render_step(status: :ok)
      render "workspaces/joinings/#{@membership.joining_step}", status: status
    end

    def refuse_without_agreeing
      @must_agree = true
      render_step(status: :unprocessable_content)
    end

    def finish_profile
      if @membership.finish_profile(**profile_params)
        flash[:just_joined] = true
        redirect_to workspace_path(@workspace), notice: t("workspaces.joinings.update.joined", community: @workspace.name)
      else
        render_step(status: :unprocessable_content)
      end
    end

    def profile_params
      params.require(:profile)
        .permit(:first_name, :last_name, :arrived_year, :arrived_year_approximate, :left_year, :left_year_approximate)
        .to_h.symbolize_keys
        .reverse_merge(first_name: "", last_name: "", arrived_year: "", left_year: "")
    end
  end
end
