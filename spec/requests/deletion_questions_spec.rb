require "rails_helper"

# Signing in while an account waits to be deleted asks first: cancel and come back, or keep it going and be signed
# out. Nothing else is reachable until they answer. /docs/developer/leaving
RSpec.describe "The question signing in asks during a deletion's 30 days", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:ana) { person_in(community, "Ana", "Ruiz") }

  before { ana.request_deletion! }

  it "doesn't cancel on signing in, and sends every page to the question" do
    sign_in(ana)

    expect(ana.reload.deletion_pending?).to be(true)
    [ home_path, workspace_path(community), edit_settings_profile_path, exits_path ].each do |path|
      get path
      expect(response).to redirect_to(deletion_question_path)
    end

    get deletion_question_path
    expect(response).to have_http_status(:ok)
    deletes_on = I18n.l((ana.deletion_requested_at + 30.days).to_date, format: :long)
    expect(parsed_page.at_css("[data-deletes-on]").text.squish).to eq(I18n.t("deletion_questions.show.lede", date: deletes_on))
  end

  it "refuses anything but a page visit until they answer" do
    sign_in(ana)

    post workspace_leaving_path(community)
    expect(response).to have_http_status(:forbidden)

    patch settings_profile_path, params: { user: { first_name: "Changed" } }
    expect(response).to have_http_status(:forbidden)
    expect(ana.reload.first_name).to eq("Ana")
  end

  it "cancels the deletion and brings them back to the communities it took them out of" do
    sign_in(ana)

    post deletion_question_path, params: { answer: "cancel" }

    expect(response).to redirect_to(home_path)
    expect(flash[:notice]).to eq(I18n.t("deletion_questions.create.cancelled"))
    expect(ana.reload.deletion_pending?).to be(false)
    expect(membership_of(ana, community).kept?).to be(true)
  end

  it "keeps the deletion going and signs them out" do
    sign_in(ana)

    post deletion_question_path, params: { answer: "keep" }

    expect(response).to redirect_to(farewell_path)
    expect(ana.reload.deletion_pending?).to be(true)
    expect(ana.sessions).to be_empty
    get home_path
    expect(response).to redirect_to(new_session_path)
  end

  it "asks again when the answer is neither" do
    sign_in(ana)

    post deletion_question_path, params: { answer: "maybe" }

    expect(response).to redirect_to(deletion_question_path)
    expect(ana.reload.deletion_pending?).to be(true)
    expect(ana.sessions).not_to be_empty
  end

  it "lets them sign out instead" do
    sign_in(ana)

    delete session_path

    expect(response).to redirect_to(new_session_path)
    expect(ana.reload.deletion_pending?).to be(true)
  end

  it "sends someone with nothing pending home, and a signed-out visitor to sign in" do
    get deletion_question_path
    expect(response).to redirect_to(new_session_path)

    other = person_in(community, "Ben", "Okafor")
    sign_in(other)
    get deletion_question_path
    expect(response).to redirect_to(home_path)

    post deletion_question_path, params: { answer: "keep" }
    expect(response).to redirect_to(home_path)
    expect(other.sessions).not_to be_empty
  end

  it "shows the goodbye to a signed-out visitor" do
    get farewell_path

    expect(response).to have_http_status(:ok)
    expect(parsed_page.at_css("h1").text).to eq(I18n.t("farewells.show.heading"))
  end
end
