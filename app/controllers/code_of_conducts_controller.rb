# The code of conduct, readable before sign-up, so an invitee knows what they are agreeing to.
class CodeOfConductsController < ApplicationController
  allow_unauthenticated_access

  def show
    @contact = CodeOfConduct.contact
  end
end
