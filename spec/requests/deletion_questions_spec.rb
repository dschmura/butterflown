require "rails_helper"

# Signing in while an account waits to be deleted asks first: cancel and come back, or keep it going and be signed
# out. Nothing else is reachable until they answer. /docs/developer/leaving
RSpec.describe "The question signing in asks during a deletion's 30 days", type: :request, community_members: true, taking_part: true do
  it "doesn't cancel on a real sign-in, and sends every page to the question" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    choir = community_with(ana)

    choir
    ana.request_deletion!

    post session_path, params: { email_address: ana.email_address, password: "SecureP@ssw0rd123!" }
    follow_redirect!

    expect(response).to redirect_to(deletion_question_path)
    expect(ana.reload.deletion_pending?).to be(true)
    expect([ membership_of(ana, community), membership_of(ana, choir) ].map(&:kept?)).to eq([ false, false ])
    [ home_path, workspace_path(community), edit_settings_profile_path, exits_path ].each do |path|
      get path
      expect(response).to redirect_to(deletion_question_path)
    end

    get deletion_question_path
    expect(response).to have_http_status(:ok)
    deletes_on = I18n.l((ana.deletion_requested_at + 30.days).to_date, format: :long)
    expect(parsed_page.at_css("[data-deletes-on]").text.squish).to eq(I18n.t("deletion_questions.show.lede", date: deletes_on))
  end

  it "refuses every request but a page visit until they answer, changing nothing, and sends Turbo's visits to the question" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    draft = private_memory(community, ana)
    ana.request_deletion!
    sign_in(ana)

    delete exit_memory_path(community, draft)
    expect(response).to have_http_status(:forbidden)
    expect(draft.reload.discarded_at).to be_nil

    get home_path, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    expect(response).to redirect_to(deletion_question_path)

    get exits_path, as: :json
    expect(response).to have_http_status(:forbidden)

    patch settings_profile_path, params: { user: { first_name: "Changed" } }
    expect(response).to have_http_status(:forbidden)
    expect(ana.reload.first_name).to eq("Ana")
  end

  it "cancels and brings back everything the request took: every community, and the name" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    choir = community_with(ana)

    choir
    ana.request_deletion!(remove_name: true)
    sign_in(ana)

    post deletion_question_path, params: { answer: "cancel" }

    expect(response).to redirect_to(home_path)
    expect(flash[:notice]).to eq(I18n.t("deletion_questions.create.cancelled"))
    expect(ana.reload).to have_attributes(deletion_requested_at: nil, deletion_removes_name: false)
    [ community, choir ].each do |place|
      expect(membership_of(ana, place)).to have_attributes(kept?: true, name_removed: false, departure: nil)
    end
  end

  it "keeps the deletion going and ends every session, on other devices too" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    ana.request_deletion!
    sign_in(ana)
    other_device = ana.sessions.create!(user_agent: "Another phone", ip_address: "127.0.0.2", last_active_at: Time.current)

    post deletion_question_path, params: { answer: "keep" }

    expect(response).to redirect_to(farewell_path(on: ana.reload.deletion_due_on.iso8601))
    expect(ana.deletion_pending?).to be(true)
    expect(Session.exists?(other_device.id)).to be(false)
    expect(ana.sessions).to be_empty
    get home_path
    expect(response).to redirect_to(new_session_path)
  end

  it "asks again when the answer is neither" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    ana.request_deletion!
    sign_in(ana)

    post deletion_question_path, params: { answer: "maybe" }

    expect(response).to redirect_to(deletion_question_path)
    expect(ana.reload.deletion_pending?).to be(true)
    expect(ana.sessions).not_to be_empty
  end

  it "lets them sign out instead" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    ana.request_deletion!
    sign_in(ana)

    delete session_path

    expect(response).to redirect_to(new_session_path)
    expect(ana.reload.deletion_pending?).to be(true)
  end

  it "sends someone with nothing pending home, and a signed-out visitor to sign in" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    get deletion_question_path
    expect(response).to redirect_to(new_session_path)

    sign_in(ana)
    get deletion_question_path
    expect(response).to redirect_to(home_path)

    post deletion_question_path, params: { answer: "keep" }
    expect(response).to redirect_to(home_path)
    expect(ana.sessions).not_to be_empty
  end

  describe "the goodbye" do
    it "shows the day it completes, when the link carries one it could be" do
      on = 30.days.from_now.to_date

      get farewell_path(on: on.iso8601)

      expect(parsed_page.at_css("[data-deletes-on]").text.squish).to eq(I18n.t("farewells.show.lede_on", date: I18n.l(on, format: :long)))
    end

    it "falls back to the days when the date is missing, malformed or one it couldn't be" do
      fallback = I18n.t("farewells.show.lede", days: 30)
      [ nil, "soon", 1.year.from_now.to_date.iso8601, 1.day.ago.to_date.iso8601 ].each do |on|
        get farewell_path(on: on)
        expect(parsed_page.at_css("[data-deletes-on]").text.squish).to eq(fallback)
      end
    end
  end
end
