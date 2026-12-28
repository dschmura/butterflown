class OnboardingsController < ApplicationController
  skip_onboarding_requirement

  def show
    return redirect_to(root_path) if Current.user.onboarded?

    case Current.user.onboarding_step
    when :workspace then redirect_to new_onboarding_workspace_path
    when :team      then redirect_to new_onboarding_team_path
    end
  end

  def update
    Current.user.update!(onboarded_at: Time.current) unless Current.user.onboarded?

    workspace = Current.user.onboarding_workspace
    redirect_to(workspace ? workspace_path(workspace) : root_path, notice: t(".complete"))
  end
end
