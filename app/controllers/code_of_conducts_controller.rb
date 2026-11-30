# The code of conduct, readable before sign-up, so an invitee knows what they are agreeing to.
class CodeOfConductsController < ApplicationController
  allow_unauthenticated_access
  # "Complete your account" asks them to read it first.
  skip_account_completion_requirement

  def show
    @contact = CodeOfConduct.contact
  end
end
