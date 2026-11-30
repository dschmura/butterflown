# "Complete your account" for one made through Google or GitHub: confirm the names, agree to the code of
# conduct. Acts only on the signed-in user's own account. See /docs/developer/joining.
class AccountCompletionsController < ApplicationController
  skip_account_completion_requirement

  before_action -> { redirect_to(after_completion_path) unless Current.user.awaiting_completion? }

  def show
    @user = Current.user
  end

  def update
    @user = Current.user
    if @user.complete_account(**completion_params)
      redirect_to after_completion_path, notice: t(".completed")
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  def completion_params
    attrs = params.require(:user).permit(:first_name, :last_name, :code_of_conduct)
    { first_name: attrs[:first_name], last_name: attrs[:last_name], code_of_conduct: attrs[:code_of_conduct] || "0" }
  end

  def after_completion_path
    session.delete(:return_to_after_completing) || authenticated_home_path
  end
end
