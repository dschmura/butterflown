require "rails_helper"

RSpec.describe "The confirmation code is sent by the press that needed it", type: :request do
  def sign_in_stale(*traits)
    create(:user, *traits).tap do |user|
      sign_in(user)
      user.sessions.update_all(reauthenticated_at: 1.hour.ago)
    end
  end

  def add_a_passkey = post(passkeys_registration_challenge_path, as: :json)

  it "emails it when email is the only way to confirm, and opens on the code field" do
    sign_in_stale(:passwordless)

    expect { add_a_passkey }.to have_enqueued_mail(ReauthenticationMailer, :code).once

    get new_settings_reauthentication_path
    expect(Capybara.string(response.body)).to have_field(I18n.t("settings.reauthentications.new.code_label"))
  end

  it "does not send another while one still works" do
    sign_in_stale(:passwordless)
    add_a_passkey

    expect { add_a_passkey }.not_to have_enqueued_mail(ReauthenticationMailer, :code)
  end

  it "sends nothing when there is a choice to make" do
    user = sign_in_stale(:passwordless)
    create(:webauthn_credential, user: user)

    expect { add_a_passkey }.not_to have_enqueued_mail(ReauthenticationMailer, :code)
  end

  it "sends nothing for opening a page, which a browser may do ahead of a click" do
    user = sign_in_stale(:passwordless)
    Operatorship.grant!(user: user)

    expect { get operations_root_path }.not_to have_enqueued_mail(ReauthenticationMailer, :code)
    expect(response).to redirect_to(new_settings_reauthentication_path)
    expect { get new_settings_reauthentication_path }.not_to have_enqueued_mail(ReauthenticationMailer, :code)
  end

  it "says to make the change again once a stopped press is confirmed" do
    user = sign_in_stale(:passwordless)
    add_a_passkey

    post settings_reauthentication_path, params: { code: ReauthenticationChallenge.issue_for(user) }

    expect(flash[:notice]).to eq(I18n.t("settings.reauthentications.create.confirmed"))
  end

  it "says nothing about repeating a change when a page was what needed confirming" do
    user = sign_in_stale(:passwordless)
    Operatorship.grant!(user: user)
    get operations_root_path

    post settings_reauthentication_path, params: { code: ReauthenticationChallenge.issue_for(user) }

    expect(response).to redirect_to(operations_root_path)
    expect(flash[:notice]).to be_nil
  end

  it "says it too after confirming with a passkey" do
    user, client = user_with_passkey
    sign_in(user)
    user.sessions.update_all(reauthenticated_at: 1.hour.ago)
    add_a_passkey
    post passkeys_reauthentication_challenge_path
    assertion = client.get(challenge: WebauthnChallenge.where(purpose: "reauthentication").last.challenge)

    post passkeys_reauthentication_confirmation_path, params: assertion.to_json, headers: { "CONTENT_TYPE" => "application/json" }

    expect(flash[:notice]).to eq(I18n.t("settings.reauthentications.create.confirmed"))
  end
end
