require "rails_helper"

RSpec.describe "Joining a community", type: :request, community_members: true, taking_part: true do
  def t(key, **options) = I18n.t("workspaces.joinings.#{key}", **options)

  it "sends a new member to the steps from anywhere in the community until they finish" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = member_in(community, :admin)
    newcomer = create(:user, first_name: "Rosa", last_name: "Lind")
    community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in(newcomer)

    get workspace_path(community)
    expect(response).to redirect_to(workspace_joining_path(community))

    get new_workspace_memory_path(community)
    expect(response).to redirect_to(workspace_joining_path(community))

    post workspace_memories_path(community), params: { memory: { visibility: "only_me" } }
    expect(response).to redirect_to(workspace_joining_path(community))
    expect(Memory.count).to eq(0)
  end

  it "still lets a new member leave" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = member_in(community, :admin)
    newcomer = create(:user, first_name: "Rosa", last_name: "Lind")
    membership = community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in(newcomer)

    delete workspace_member_path(community, membership)

    expect(membership.reload).to be_discarded
  end

  it "walks through the welcome, the code of conduct, mentions and the profile, then lands on the feed" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = member_in(community, :admin)
    newcomer = create(:user, first_name: "Rosa", last_name: "Lind")
    membership = community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in(newcomer)

    get workspace_joining_path(community)
    expect(parsed_page.css("h1").text).to include(t("welcome.heading", community: "Lakeside School"))
    expect(parsed_page.text).to include("We keep the lake's stories here.")
    patch workspace_joining_path(community), params: { step: "welcome" }
    expect(response).to redirect_to(workspace_joining_path(community))

    get workspace_joining_path(community)
    expect(parsed_page.text).to include(t("guidelines.agree", app_name: I18n.t("application.name")))
    expect(parsed_page.at_css("a[href='#{code_of_conduct_path}']")).to be_present
    patch workspace_joining_path(community), params: { step: "guidelines" }
    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.text).to include(t("guidelines.must_agree"))
    patch workspace_joining_path(community), params: { step: "guidelines", agree: "1" }
    expect(CodeOfConductAcceptance.where(user: newcomer, workspace: community)).to exist

    get workspace_joining_path(community)
    expect(parsed_page.at_css("input[type=radio][value=approve][checked]")).to be_present
    patch workspace_joining_path(community), params: { step: "mentions", mention_setting: "okay" }
    expect(membership.reload.mention_setting).to eq("okay")

    get workspace_joining_path(community)
    expect(parsed_page.at_css("input[name='profile[first_name]']")["value"]).to eq("Rosa")
    expect(parsed_page.at_css("input[name='profile[left_year]']")["aria-required"]).to be_nil
    patch workspace_joining_path(community), params: { step: "profile", profile: { first_name: "", last_name: "Lind", arrived_year: "", left_year: "" } }
    expect(response).to have_http_status(:unprocessable_content)
    # Each message once, as written: no attribute name in front of a message that already names it.
    expect(parsed_page.css("[data-slot='error-summary'] li").map { |item| item.text.strip }).to contain_exactly(
      I18n.t("activerecord.errors.models.membership.attributes.arrived_year.blank"),
      "#{User.human_attribute_name(:first_name)} #{I18n.t('errors.messages.blank')}"
    )
    expect(parsed_page.css("label").map(&:text).map(&:strip)).to include(
      t("profile.arrived_year_approximate"), t("profile.left_year_approximate")
    )
    patch workspace_joining_path(community), params: { step: "profile", profile: { first_name: "Rosa", last_name: "Lind", arrived_year: "1994",
                                                                                   arrived_year_approximate: "1", left_year: "1997" } }

    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:notice]).to eq(t("update.joined", community: "Lakeside School"))
    expect(membership.reload).to have_attributes(joining_step: nil, arrived_year: 1994, arrived_year_approximate: true, left_year: 1997)
    get workspace_path(community)
    expect(response).to have_http_status(:ok)
    expect(parsed_page.text).to include(I18n.t("workspaces.memories.index.just_joined.heading", community: "Lakeside School"))
  end

  it "answers a stale step by going to the current one, not by skipping the code" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = member_in(community, :admin)
    newcomer = create(:user, first_name: "Rosa", last_name: "Lind")
    membership = community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in(newcomer)

    patch workspace_joining_path(community), params: { step: "mentions", mention_setting: "okay" }

    expect(response).to redirect_to(workspace_joining_path(community))
    expect(membership.reload).to have_attributes(joining_step: "welcome", mention_setting: "approve")
  end

  it "sends someone who has finished to the feed" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = member_in(community, :admin)
    newcomer = create(:user, first_name: "Rosa", last_name: "Lind")
    membership = community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in(newcomer)

    membership.update!(joining_step: nil)

    get workspace_joining_path(community)

    expect(response).to redirect_to(workspace_path(community))
  end

  it "shows a community without a welcome of its own a plain one" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = member_in(community, :admin)
    newcomer = create(:user, first_name: "Rosa", last_name: "Lind")
    community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in(newcomer)

    community.update!(welcome: nil)

    get workspace_joining_path(community)

    expect(parsed_page.text).to include(t("welcome.no_welcome", community: "Lakeside School"))
  end
end
