require "rails_helper"

RSpec.describe "Joining a community", type: :system, community_members: true do
  def t(key, **options) = I18n.t(key, **options)

  def app_name = t("application.name")

  it "takes an invitee from the invitation, through sign-up and the four steps, to the feed" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:invite_only)
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("conduct@example.com")
    create(:membership, :admin, user: admin, workspace: community)

    allow(Rails.configuration.x.code_of_conduct).to receive(:required).and_return(true)
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"), invited_by: admin,
                                               invitee_name: "Rosa Lind", note: "You rowed with us in 1996.")

    visit accept_invitation_path(token: invitation.token)
    expect(page).to have_css("h1", text: t("invitation_accepts.show.title_to", community: "Lakeside School"))
    expect(page).to have_css("blockquote", text: "You rowed with us in 1996.")
    expect_aaa_in_both_themes
    click_link t("invitation_accepts.show.continue_with_email")

    visit magic_link_callback_path(token: request_magic_link("rosa@example.com"))
    expect_aaa_in_both_themes
    register_through_form(first_name: "Rosa", last_name: "Lind")
    expect(page).to have_selector(:element, "h1", text: t("code_of_conducts.show.title"))
    click_button t("code_of_conducts.show.agree")

    expect(page).to have_css("h1", text: t("workspaces.joinings.welcome.heading", community: "Lakeside School"))
    expect(page).to have_css("blockquote", text: "We keep the lake's stories here.")
    expect(find("[aria-current=step]").ancestor("li")).to have_text(t("workspaces.joinings.steps.welcome"))
    expect_aaa_in_both_themes
    click_button t("workspaces.joinings.continue")

    expect(page).to have_css("h1", text: t("workspaces.joinings.guidelines.heading"))
    expect(page).to have_link("conduct@example.com", href: "mailto:conduct@example.com")
    click_button t("workspaces.joinings.continue")
    expect(page).to have_text(t("workspaces.joinings.guidelines.must_agree"))
    expect(page).to have_field(t("workspaces.joinings.guidelines.agree", app_name: app_name), unchecked: true)
    expect_aaa_in_both_themes
    check t("workspaces.joinings.guidelines.agree", app_name: app_name)
    click_button t("workspaces.joinings.continue")

    expect(page).to have_css("h1", text: t("workspaces.joinings.mentions.heading"))
    expect(page).to have_checked_field(t("workspaces.joinings.mentions.approve"))
    expect_aaa_in_both_themes
    choose t("workspaces.joinings.mentions.okay")
    click_button t("workspaces.joinings.continue")

    expect(page).to have_css("h1", text: t("workspaces.joinings.profile.heading"))
    expect(page).to have_field(t("workspaces.joinings.profile.first_name"), with: "Rosa")
    click_button t("workspaces.joinings.profile.finish", community: "Lakeside School")
    expect_error_summary_focused
    expect_aaa_in_both_themes
    fill_in t("workspaces.joinings.profile.arrived_year"), with: "1994"
    fill_in t("workspaces.joinings.profile.left_year"), with: "1997"
    check t("workspaces.joinings.profile.arrived_year_approximate")
    click_button t("workspaces.joinings.profile.finish", community: "Lakeside School")

    expect(page).to have_text(t("workspaces.joinings.update.joined", community: "Lakeside School"))
    expect(page).to have_css("h2", text: t("workspaces.memories.index.just_joined.heading", community: "Lakeside School"))
    rosa = User.find_by!(email_address: "rosa@example.com")
    expect(rosa.memberships.find_by!(workspace: community)).to have_attributes(joining_step: nil, mention_setting: "okay", arrived_year: 1994, arrived_year_approximate: true)
    expect(rosa).to be_accepted_code_of_conduct
    expect(rosa.code_of_conduct_acceptances.pluck(:workspace_id)).to contain_exactly(community.id)
  end

  it "tells a new member why they were sent back to the steps" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:invite_only)
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("conduct@example.com")
    create(:membership, :admin, user: admin, workspace: community)

    newcomer = create(:user)
    community.admit(newcomer, role: Role.system_default!("member"), granted_by: admin)
    sign_in_via_form(newcomer)

    visit new_workspace_memory_path(community)

    expect(page).to have_css("[role=status]", text: t("workspaces.joinings.finish_first"))
    expect_aaa_in_both_themes
  end

  it "lets an admin write the welcome new members read first" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:invite_only)
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("conduct@example.com")
    create(:membership, :admin, user: admin, workspace: community)

    sign_in_via_form(admin)
    visit edit_workspace_settings_path(community)

    fill_in t("workspaces.settings.edit.welcome_label"), with: "Pull up a chair."
    expect_aaa_in_both_themes
    click_button t("workspaces.settings.edit.welcome_submit")

    expect(page).to have_text(t("workspaces.settings.update.success"))
    expect(community.reload.welcome).to eq("Pull up a chair.")

    fill_in t("workspaces.settings.edit.invitation_message_label"), with: "%{inviter} saved you a seat at %{community}."
    click_button t("workspaces.settings.edit.invitation_message_submit")
    expect(page).to have_css("figure", text: "Pat Moreno saved you a seat at Lakeside School.")
    expect_aaa_in_both_themes
  end

  it "reads the code of conduct to anyone, in both themes" do
    community = lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.")
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:invite_only)
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("conduct@example.com")
    create(:membership, :admin, user: admin, workspace: community)

    allow(Rails.configuration.x.code_of_conduct).to receive(:required).and_return(true)
    visit code_of_conduct_path

    expect(page).to have_css("h1", text: t("code_of_conducts.show.heading", app_name: app_name))
    expect_aaa_in_both_themes
  end
end
