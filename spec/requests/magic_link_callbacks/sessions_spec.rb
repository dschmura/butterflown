require "rails_helper"

# Signing in with a magic link is the create of a session nested under the
# callback: POST /magic_link_callback/:token/session. Was
# the sign_in member action on MagicLinkCallbacksController (#1007). GET on the callback only
# renders the confirmation (SEC-5); this POST is the state-changing half.
RSpec.describe "Magic Link Callback Sessions", type: :request do
  def sign_in_by_link(user, user_agent:)
    post magic_link_callback_session_path(MagicLinkToken.create_for_email(user.email_address)), headers: { "User-Agent" => user_agent }
  end

  def new_device_alerts = Noticed::Event.where(type: "SignInFromNewDeviceNotifier")

  describe "POST /magic_link_callback/:token/session" do
    it "consumes the token and signs the existing user in" do
      user = create(:user)
      token = MagicLinkToken.create_for_email(user.email_address)

      post magic_link_callback_session_path(token)
      expect(MagicLinkToken.find_by(token_digest: MagicLinkToken.digest(token)).consumed_at).to be_present
      expect(response).to redirect_to(home_path)

      get workspaces_path

      expect(response).to have_http_status(:ok) # session established
    end

    it "honors the set_password intent's return path" do
      user = create(:user)
      token = MagicLinkToken.create_for_email(user.email_address, intent: "set_password")

      post magic_link_callback_session_path(token)

      expect(response).to redirect_to(edit_settings_password_path)
    end

    it "rejects an already-consumed token" do
      user = create(:user)
      token = MagicLinkToken.create_for_email(user.email_address)
      MagicLinkToken.consume!(token)

      post magic_link_callback_session_path(token)

      expect(response).to redirect_to(new_session_path)
      expect(flash[:alert]).to be_present
    end

    it "rejects a bogus token" do
      post magic_link_callback_session_path("nope")

      expect(response).to redirect_to(new_session_path)
    end

    it "refuses a suspended user's otherwise-valid link" do
      suspended_user = create(:user, :suspended)
      token = MagicLinkToken.create_for_email(suspended_user.email_address)

      post magic_link_callback_session_path(token)

      expect(response).to redirect_to(new_session_path)
      expect(flash[:alert]).to eq(I18n.t("sessions.create.suspended"))
      expect(suspended_user.sessions.count).to eq(0)
    end

    it "tells a suspended user how to reach the operator, when the app names a contact" do
      allow(Rails.configuration.x.operator).to receive(:contact).and_return("help@example.org")
      suspended_user = create(:user, :suspended)
      token = MagicLinkToken.create_for_email(suspended_user.email_address)

      post magic_link_callback_session_path(token)

      expect(flash[:alert]).to eq(I18n.t("sessions.create.suspended_reach", contact: "help@example.org"))
      expect(flash[:alert]).to include("help@example.org")
    end

    it "signs in a browser whose user agent runs past 512 bytes" do
      user = create(:user)

      sign_in_by_link(user, user_agent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_2) ".ljust(513, "x"))

      expect(response).to redirect_to(home_path)
      expect(user.sessions.sole.user_agent.bytesize).to eq(512)
    end

    it "remembers and reports the browser by the user agent the session kept" do
      user = create(:user)

      sign_in_by_link(user, user_agent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_2) ".ljust(600, "x"))

      kept = user.sessions.sole.user_agent
      expect(new_device_alerts.sole.params.with_indifferent_access[:user_agent]).to eq(kept)
      expect(user.reload.last_known_browsers.sole["digest"]).to eq(User.browser_digest(kept, "Macintosh"))
    end

    it "signs in a short non-ASCII user agent sent as raw bytes" do
      user = create(:user)

      sign_in_by_link(user, user_agent: "Mozilla/5.0 (Macintosh) Füchschen".b)

      expect(response).to redirect_to(home_path)
      expect(new_device_alerts.sole.params.with_indifferent_access[:user_agent]).to eq("Mozilla/5.0 (Macintosh) Füchschen")
    end

    it "signs in a user agent holding a byte that isn't UTF-8, and alerts once" do
      user = create(:user)

      sign_in_by_link(user, user_agent: "Mozilla/5.0 (Macintosh) F\xFCchschen".b)

      expect(response).to redirect_to(home_path)
      expect(new_device_alerts.count).to eq(1)
    end

    it "keeps an ordinary forwarded address on the session" do
      user = create(:user)

      post magic_link_callback_session_path(MagicLinkToken.create_for_email(user.email_address)),
        headers: { "X-Forwarded-For" => "203.0.113.7" }

      expect(user.sessions.sole.ip_address).to eq("203.0.113.7")
    end

    it "signs in a forwarded address too long to keep, and keeps none" do
      user = create(:user)

      post magic_link_callback_session_path(MagicLinkToken.create_for_email(user.email_address)),
        headers: { "X-Forwarded-For" => "fe80::1%#{"a" * 80}" }

      expect(response).to redirect_to(home_path)
      expect(user.sessions.sole.ip_address).to be_nil
    end

    it "names the device on the sessions page when the cut landed inside a character" do
      user = create(:user)

      sign_in_by_link(user, user_agent: ("Mozilla/5.0 (Macintosh)" + "é" * 400).b)
      get settings_sessions_path

      expect(response).to have_http_status(:ok)
      expect(Capybara.string(response.body)).to have_css("p", text: "macOS")
    end

    # #846. A second POST of the token that just signed this browser in — a
    # double-click, a browser retry, a Capybara re-dispatch on a loaded shard.
    # The token is spent, so `consume!` returns nil and the old code answered
    # "This magic link is invalid or has expired" on the signed-in homepage:
    # the user IS signed in, and is told the opposite. In CI that surfaced as
    # `sign_in_via_form` failing inside an unrelated spec.
    describe "a replayed sign-in POST" do
      it "tells a signed-in owner they are signed in, not that the link expired" do
        user = create(:user)
        token = MagicLinkToken.create_for_email(user.email_address)
        post magic_link_callback_session_path(token)

        post magic_link_callback_session_path(token)

        expect(response).to redirect_to(home_path) # authenticated_home_path for a member: My Butterflown
        expect(flash[:alert]).to be_blank
        expect(flash[:notice]).to eq(I18n.t("authentication.already_signed_in"))
      end

      # A replay goes home with already_signed_in, not the token's intent: a spent token
      # may be superseded and never clicked (#1083).
      it "does not route a replay by the spent token's intent" do
        user = create(:user)
        token = MagicLinkToken.create_for_email(user.email_address, intent: "set_password")
        post magic_link_callback_session_path(token)

        post magic_link_callback_session_path(token)

        expect(response).to redirect_to(home_path) # authenticated_home_path for a member: My Butterflown
      end

      # A superseded link was never redeemed, so it is not a replay: the signed-in owner
      # is told the link is invalid, not that they already used it (#1083).
      it "does not read a superseded link the user never clicked as a replay" do
        user = create(:user)
        superseded = MagicLinkToken.create_for_email(user.email_address, intent: "set_password")
        current = MagicLinkToken.create_for_email(user.email_address)
        post magic_link_callback_session_path(current)

        post magic_link_callback_session_path(superseded)

        expect(response).to redirect_to(root_path)
        expect(flash[:notice]).not_to eq(I18n.t("authentication.already_signed_in"))
        expect(flash[:alert]).to eq(I18n.t("magic_link_callbacks.show.invalid"))
      end

      it "starts no second session" do
        user = create(:user)
        token = MagicLinkToken.create_for_email(user.email_address)
        post magic_link_callback_session_path(token)

        expect { post magic_link_callback_session_path(token) }
          .not_to change { user.sessions.count }
      end

      # The fence. Only the address the token belongs to may read a spent
      # token as its own replay — otherwise a signed-in visitor holding
      # somebody else's used link would be told they are that person.
      it "still rejects a spent token belonging to a different address" do
        user = create(:user)
        other = create(:user)
        others_token = MagicLinkToken.create_for_email(other.email_address)
        MagicLinkToken.consume!(others_token)

        post magic_link_callback_session_path(MagicLinkToken.create_for_email(user.email_address))
        post magic_link_callback_session_path(others_token)

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t("magic_link_callbacks.show.invalid"))
      end
    end
  end

  describe "POST /magic_link_callback/:token/session with no user for the address" do
    it "spends the token and refuses" do
      token = MagicLinkToken.create_for_email("nobody@example.com")

      post magic_link_callback_session_path(token)

      expect(response).to redirect_to(new_session_path)
      expect(flash[:alert]).to eq(I18n.t("magic_link_callbacks.show.invalid"))
      expect(MagicLinkToken.find_valid(token)).to be_nil
    end
  end
end
