require "rails_helper"

RSpec.describe "OAuth sign-up for an admitted access request", type: :request do
  def present_identity(strategy, email_verified: nil)
    info = { email: "hopeful@example.com", first_name: "Hope", last_name: "Ful", email_verified: email_verified }
    OmniAuth.config.mock_auth[strategy] = OmniAuth::AuthHash.new(
      provider: strategy.to_s, uid: "admitted-#{strategy}-uid", info: info.compact,
      credentials: { token: "tok", refresh_token: "rtok", expires_at: 1.hour.from_now.to_i }
    )
  end

  def admitted_request
    create(:access_request, email_address: "hopeful@example.com", admitted_at: Time.current)
  end

  def park_invitation_that_goes_stale
    invitation = create(:invitation, email: "hopeful@example.com")
    post accept_invitation_path(token: invitation.token)
    invitation.update!(expires_at: 1.day.ago)
  end

  def expect_refused_sign_up
    expect(response).to redirect_to(new_session_path)
    expect(flash[:alert]).to eq(I18n.t("registrations.closed.oauth_blocked"))
  end

  Rails.application.config.x.oauth_providers.each_key do |strategy|
    context "through #{strategy}" do
      it "signs up an admitted address the provider verified and deletes its request" do
        configure_invite_only_signup
        admitted_request
        present_identity(strategy)

        expect {
          get "/auth/#{strategy}/callback"
        }.to change(User, :count).by(1).and change(AccessRequest, :count).by(-1)

        expect(response).to redirect_to(home_path)
      end

      it "refuses an admitted address the provider reports unverified" do
        configure_invite_only_signup
        admitted_request
        present_identity(strategy, email_verified: false)

        expect {
          get "/auth/#{strategy}/callback"
        }.not_to change(User, :count)

        expect_refused_sign_up
        expect(AccessRequest.exists?(email_address: "hopeful@example.com")).to be true
      end

      it "refuses a verified address whose request is still pending" do
        configure_invite_only_signup
        create(:access_request, email_address: "hopeful@example.com")
        present_identity(strategy)

        expect {
          get "/auth/#{strategy}/callback"
        }.not_to change(User, :count)

        expect_refused_sign_up
      end

      it "keeps the request when the sign-up rolls back" do
        configure_invite_only_signup
        admitted_request
        park_invitation_that_goes_stale
        present_identity(strategy)

        expect {
          get "/auth/#{strategy}/callback"
        }.not_to change(User, :count)

        expect(flash[:alert]).to eq(I18n.t("omniauth_callbacks.create.linking_failed"))
        expect(AccessRequest.exists?(email_address: "hopeful@example.com")).to be true
      end
    end
  end
end
