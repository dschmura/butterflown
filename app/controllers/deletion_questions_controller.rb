# The question signing in asks while an account waits to be deleted: cancel it and come back to every community the
# request took them out of, or keep it going and be signed out. Anyone else is sent home. See /docs/developer/leaving.
class DeletionQuestionsController < ApplicationController
  skip_deletion_question
  skip_onboarding_requirement
  # Asked before the code of conduct: someone leaving shouldn't have to agree to stay long enough to say so.
  skip_before_action :require_code_of_conduct

  before_action :require_a_pending_deletion

  def show
    authorize Current.user, :answer?, policy_class: Settings::AccountDeletionPolicy
  end

  def create
    authorize Current.user, :answer?, policy_class: Settings::AccountDeletionPolicy

    case params[:answer]
    when "cancel"
      Current.user.cancel_deletion!
      redirect_to authenticated_home_path, notice: t(".cancelled"), status: :see_other
    when "keep"
      due_on = Current.user.deletion_due_on
      Current.user.sessions.destroy_all
      cookies.delete(:session_id)
      redirect_to farewell_path(on: due_on.iso8601), status: :see_other
    else
      redirect_to deletion_question_path, status: :see_other
    end
  end

  private

  def require_a_pending_deletion
    redirect_to authenticated_home_path unless Current.user.deletion_pending?
  end
end
