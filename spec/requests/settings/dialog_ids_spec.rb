require "rails_helper"

RSpec.describe "Settings dialogs keep their id between renders", type: :request do
  it "for each passkey" do
    create_list(:webauthn_credential, 2, user: sign_in_new_user)

    expect_the_same_dialogs_twice settings_passkeys_path, count: 2
  end

  it "for each connected account" do
    user = sign_in_new_user
    create(:authentication, :google, :verified, user: user)

    expect_the_same_dialogs_twice settings_connected_accounts_path, count: 2
  end
end
