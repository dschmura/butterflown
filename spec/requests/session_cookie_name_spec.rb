# frozen_string_literal: true

require "rails_helper"

RSpec.describe "The session cookie's name", type: :request do
  def sign_in_by_magic_link(user)
    post magic_link_callback_session_path(magic_link_callback_token: MagicLinkToken.create_for_email(user.email_address))
  end

  def name_the_session_cookie(name)
    allow(Rails.configuration.x).to receive(:session_cookie).and_return(name)
  end

  it "is session_id unless the environment names it" do
    sign_in_by_magic_link(create(:user))

    expect(cookies[:session_id]).to be_present
  end

  it "signs in under the name the environment gives it" do
    name_the_session_cookie(:session_id_3100)

    sign_in_by_magic_link(create(:user))

    expect([ cookies[:session_id_3100], cookies[:session_id] ]).to match([ be_present, be_blank ])
  end

  it "resumes a session from the named cookie" do
    name_the_session_cookie(:session_id_3100)
    sign_in_by_magic_link(create(:user))

    get edit_settings_profile_path

    expect(response).to have_http_status(:ok)
  end
end
