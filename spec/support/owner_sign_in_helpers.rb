# Signs in the owner of a fresh workspace and returns their membership.
module OwnerSignInHelpers
  def signed_in_workspace_owner
    membership = create(:membership, :owner)
    sign_in(membership.user)
    membership
  end
end

RSpec.configure do |config|
  config.include OwnerSignInHelpers, type: :request
end
