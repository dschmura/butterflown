require "rails_helper"

RSpec.describe "Onboarding · team step", type: :request do
  def team_step_scene
    workspace = create(:workspace)
    user = create(:user, :with_zero_workspaces)
    sign_in_as_owner_of(workspace, user: user)
    [ user, workspace ]
  end

  it "renders the invite form" do
    configure_onboarding
    team_step_scene

    get new_onboarding_team_path

    expect(response).to have_http_status(:ok)
  end

  # A fixed step label cannot be a word the vocabulary can turn a noun into. (#1144)
  it "names two steps, the second distinct from the workspace noun" do
    configure_onboarding
    team_step_scene
    renamed = Vocabulary.tokens.merge(workspace: "team", workspaces: "teams", Workspace: "Team", Workspaces: "Teams")
    allow(Vocabulary).to receive(:tokens).and_return(renamed)

    get new_onboarding_team_path

    labels = Nokogiri::HTML(response.body).css("ol[aria-label] li p").map { |p| p.text.strip }
    expect(labels.size).to eq(2)
    expect(labels).to eq(labels.uniq)
  end

  # Two realistic addresses as a placeholder read as values already typed; the
  # members page's field carries a hint and no placeholder. (#1144)
  it "hints the email field instead of pre-filling it with example addresses" do
    configure_onboarding
    team_step_scene

    get new_onboarding_team_path

    html = Capybara.string(response.body)
    textarea = html.find(:field, name: "invitation[emails]")
    expect(textarea[:placeholder]).to be_nil
    expect(html).to have_text(I18n.t("onboarding.teams.new.emails_help"))
  end

  it "sends invites, completes onboarding, and lands on the workspace" do
    configure_onboarding
    user, workspace = team_step_scene
    role = Role.system_default!("member")

    expect {
      post onboarding_team_path, params: {
        invitation: { emails: "sam@example.com, lee@example.com", role_id: role.id }
      }
    }.to change(Invitation, :count).by(2)

    expect(user.reload.onboarded?).to be(true)
    expect(response).to redirect_to(workspace_path(workspace))
    expect(flash[:notice]).to eq(I18n.t("onboarding.teams.create.sent"))
  end

  it "re-renders when no emails are provided" do
    configure_onboarding
    user, = team_step_scene
    role = Role.system_default!("member")

    post onboarding_team_path, params: { invitation: { emails: "", role_id: role.id } }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(flash[:alert]).to eq(I18n.t("onboarding.teams.create.no_emails"))
    expect(user.reload.onboarded?).to be(false)
  end

  it "skipping (PATCH onboarding) lands on the workspace without invites, even with a project" do
    configure_onboarding
    user, workspace = team_step_scene
    create(:project, workspace: workspace)

    expect {
      patch onboarding_path
    }.not_to change(Invitation, :count)

    expect(user.reload.onboarded?).to be(true)
    expect(response).to redirect_to(workspace_path(workspace))
    expect(flash[:notice]).to eq(I18n.t("onboardings.update.complete"))
  end
end
