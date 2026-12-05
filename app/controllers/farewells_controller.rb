# The page after asking to delete an account, or after choosing to keep it going: what happens next, and that
# signing in within 30 days asks whether to cancel. Shown signed out; it says nothing about anyone. See /docs/developer/leaving.
class FarewellsController < ApplicationController
  allow_unauthenticated_access
  skip_deletion_question
  skip_onboarding_requirement

  # The day it completes, carried in the link from the page that asked: shown only if it could be one.
  def show
    date = Date.iso8601(params[:on].to_s)
    @deletes_on = date if date.between?(Date.current, Date.current + User::AccountDeletion::DELETION_HELD_FOR)
  rescue Date::Error
    @deletes_on = nil
  end
end
