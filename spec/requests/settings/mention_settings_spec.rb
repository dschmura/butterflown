require "rails_helper"

# How someone appears when mentioned, chosen for each community they belong to. /docs/developer/mentions
RSpec.describe "Settings::MentionSettings", type: :request, community_members: true do
  it "asks a signed-out visitor to sign in" do
    get edit_settings_mention_settings_path
    expect(response).to redirect_to(new_session_path)
  end

  it "offers the choice once for each community they belong to, with the one they chose already picked" do
    community = lakeside
    other_community = create(:workspace, name: "Hillcrest Camp")
    member = member_in(community)

    create(:membership, user: member, workspace: other_community, mention_setting: "okay")
    sign_in(member)

    get edit_settings_mention_settings_path

    page = Capybara.string(response.body)
    lakeside_choice = page.find("fieldset[data-mention-setting='#{community.id}']")
    hillcrest_choice = page.find("fieldset[data-mention-setting='#{other_community.id}']")
    expect(lakeside_choice).to have_css("legend", text: "Lakeside School")
    expect(lakeside_choice).to have_checked_field(I18n.t("settings.mention_settings.edit.approve"))
    expect(hillcrest_choice).to have_css("legend", text: "Hillcrest Camp")
    expect(hillcrest_choice).to have_checked_field(I18n.t("settings.mention_settings.edit.okay"))
  end

  it "leaves out a community they've left" do
    community = lakeside
    other_community = create(:workspace, name: "Hillcrest Camp")
    member = member_in(community)

    create(:membership, :deactivated, user: member, workspace: other_community)
    sign_in(member)

    get edit_settings_mention_settings_path

    expect(response.body).not_to include("Hillcrest Camp")
  end

  it "saves each community's choice and says so" do
    community = lakeside
    other_community = create(:workspace, name: "Hillcrest Camp")
    member = member_in(community)

    membership = create(:membership, user: member, workspace: other_community)
    sign_in(member)

    patch settings_mention_settings_path, params: { mention_settings: { community.id => "okay", other_community.id => "approve" } }

    expect(response).to redirect_to(edit_settings_mention_settings_path)
    expect(flash[:notice]).to eq(I18n.t("settings.mention_settings.update.saved"))
    expect(community.memberships.find_by(user: member).mention_setting).to eq("okay")
    expect(membership.reload.mention_setting).to eq("approve")
  end

  it "never changes the choice of anyone else, or in a community they don't belong to" do
    community = lakeside
    other_community = create(:workspace, name: "Hillcrest Camp")
    member = member_in(community)

    someone_else = create(:membership, workspace: other_community)
    sign_in(member)

    patch settings_mention_settings_path, params: { mention_settings: { other_community.id => "okay" } }

    expect(response).to redirect_to(edit_settings_mention_settings_path)
    expect(community.memberships.find_by(user: member).mention_setting).to eq("approve")
    expect(someone_else.reload.mention_setting).to eq("approve")
    expect(Membership.where(user: member, workspace: other_community)).to be_empty
  end

  it "refuses a choice that isn't one of the two, and keeps what was there" do
    community = lakeside
    member = member_in(community)

    sign_in(member)

    patch settings_mention_settings_path, params: { mention_settings: { community.id => "everyone" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(flash[:alert]).to eq(I18n.t("settings.mention_settings.update.unknown"))
    expect(community.memberships.find_by(user: member).mention_setting).to eq("approve")
  end
end
