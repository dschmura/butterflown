# The page after asking to delete an account, or after choosing to keep it going: what happens next, and that
# signing in within 30 days asks whether to cancel. Shown signed out; it says nothing about anyone. See /docs/developer/leaving.
class FarewellsController < ApplicationController
  allow_unauthenticated_access
  skip_deletion_question
  skip_onboarding_requirement

  def show; end
end
