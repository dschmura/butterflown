require "rails_helper"

# Asking to delete your account from Settings: what happens, the name choice, a tick that you understand, a recent
# proof of who you are, and a successor first for a community you alone own. /docs/developer/leaving
RSpec.describe "Deleting your account", type: :request, community_members: true, taking_part: true do
  def ask(understood: "1", remove_name: "0")
    post settings_account_deletion_path, params: { account_deletion: { understood: understood, remove_name: remove_name } }
  end

  it "says what happens, then asks: they leave every community, are signed out, and see the goodbye" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    memory = community_memory(community, ana)
    sign_in(ana)

    get new_settings_account_deletion_path
    expect(response).to have_http_status(:ok)
    expect(parsed_page.css("[data-deletion-effects] li").size).to eq(6)

    ask

    expect(response).to redirect_to(farewell_path(on: ana.reload.deletion_due_on.iso8601))
    expect(ana).to have_attributes(deletion_pending?: true, deletion_removes_name: false)
    expect(ana.sessions).to be_empty
    expect(membership_of(ana, community).departure).to eq("left")
    expect(memory.reload.credit).to have_attributes(name: "Ana Ruiz", former_member?: true)

    get home_path
    expect(response).to redirect_to(new_session_path)
  end

  it "takes their name off what they shared when they ask" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    sign_in(ana)

    ask(remove_name: "1")

    expect(ana.reload.deletion_removes_name).to be(true)
    expect(membership_of(ana, community).name_removed).to be(true)
  end

  it "asks again, changing nothing, until they tick that they understand" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    sign_in(ana)

    ask(understood: "0")

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("title").text).to start_with("Error:")
    expect(parsed_page.at_css("#account_deletion_understood")["aria-invalid"]).to eq("true")
    expect(ana.reload.deletion_pending?).to be(false)
    expect(membership_of(ana, community).kept?).to be(true)
  end

  it "tells a community's only owner to choose someone first, and changes nothing" do
    community = lakeside
    owner = owner_in(community)

    sign_in(owner)

    get new_settings_account_deletion_path
    expect(parsed_page.at_css("[data-sole-owner]").text).to include("Lakeside School")
    expect(parsed_page.at_css("form[action='#{settings_account_deletion_path}']")).to be_nil

    ask

    expect(response).to have_http_status(:unprocessable_content)
    expect(owner.reload.deletion_pending?).to be(false)
    expect(membership_of(owner, community).kept?).to be(true)
  end

  it "goes ahead on a proof of who they are given just inside the window" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    sign_in(ana)
    ana.sessions.update_all(reauthenticated_at: Session.reauth_window.ago + 1.minute)

    ask

    expect(response).to redirect_to(farewell_path(on: ana.reload.deletion_due_on.iso8601))
  end

  it "needs a recent proof of who they are" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    sign_in(ana)
    ana.sessions.update_all(reauthenticated_at: Session.reauth_window.ago - 1.minute)

    get new_settings_account_deletion_path
    expect(response).to redirect_to(new_settings_reauthentication_path)

    ask
    expect(response).to redirect_to(new_settings_reauthentication_path)
    expect(ana.reload.deletion_pending?).to be(false)
  end

  it "needs that proof even where reauthentication is turned off" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    enabled = Rails.configuration.x.session.reauth_enabled
    Rails.configuration.x.session.reauth_enabled = false
    sign_in(ana)
    ana.sessions.update_all(reauthenticated_at: Session.reauth_window.ago - 1.minute)

    ask

    expect(response).to redirect_to(new_settings_reauthentication_path)
    expect(ana.reload.deletion_pending?).to be(false)
  ensure
    Rails.configuration.x.session.reauth_enabled = enabled
  end

  it "asks a signed-out visitor to sign in" do
    community = lakeside
    owner_in(community)

    get new_settings_account_deletion_path
    expect(response).to redirect_to(new_session_path)

    post settings_account_deletion_path, params: { account_deletion: { understood: "1" } }
    expect(response).to redirect_to(new_session_path)
  end

  it "keeps asking to a sensible number an hour" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    with_real_rate_limits
    sign_in(ana)
    Settings::AccountDeletionsController::REQUESTS_AN_HOUR.times { ask(understood: "0") }

    ask

    expect(response).to redirect_to(new_settings_account_deletion_path)
    expect(flash[:alert]).to eq(I18n.t("settings.account_deletions.rate_limited"))
    expect(ana.reload.deletion_pending?).to be(false)

    ben = person_in(community, "Ben", "Okafor")
    sign_in(ben)
    ask
    expect(ben.reload.deletion_pending?).to be(true)
  end
end
