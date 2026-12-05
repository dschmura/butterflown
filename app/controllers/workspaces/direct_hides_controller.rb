module Workspaces
  # An admin hiding what they came across at once, with a reason, filed as a flag in their name for another admin to
  # decide (Flag.hide_directly!, FlagPolicy#hide_directly?). See /docs/developer/moderation.
  class DirectHidesController < ApplicationController
    include WorkspaceScoped
    include FlaggableFinding

    rate_limit to: ModerationItems::CHANGES_AN_HOUR, within: 1.hour, only: :create, scope: "moderation", name: "moderation",
      by: -> { Current.user.id },
      with: -> { redirect_to workspace_path(@workspace), alert: t("workspaces.moderation.rate_limited") }

    def new
      @flag = authorize(Flag.new(flaggable: flaggable(params[:flaggable_type], params[:flaggable_id]), flagger: Current.user), :hide_directly?)
    end

    def create
      @flag = Flag.new(flaggable: flaggable(hide_params[:flaggable_type], hide_params[:flaggable_id]), flagger: Current.user,
        reason: hide_params[:reason].to_s.strip)
      authorize @flag, :hide_directly?
      return ask_for_a_reason if @flag.reason.blank?

      Flag.hide_directly!(@flag.flaggable, by: Current.user, reason: @flag.reason)
      redirect_to workspace_path(@workspace), notice: t(".hidden")
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      redirect_to workspace_path(@workspace), alert: t(".already")
    end

    private

    def hide_params = params.require(:flag).permit(:flaggable_type, :flaggable_id, :reason)

    def ask_for_a_reason
      @flag.errors.add(:reason, :blank)
      render :new, status: :unprocessable_content
    end
  end
end
