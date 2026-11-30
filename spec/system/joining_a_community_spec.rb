require "rails_helper"

RSpec.describe "Joining a community", type: :system, community_members: true do
  def t(key, **options) = I18n.t(key, **options)

  def app_name = t("application.name")

  let(:community) { lakeside(welcome: "We keep the lake's stories here. Be gentle with each other.") }
  let(:admin) { create(:user, first_name: "Pat", last_name: "Moreno") }

  before do
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:invite_only)
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("conduct@example.com")
    create(:membership, :admin, user: admin, workspace: community)
  end

  it "takes an invitee from the invitation, through sign-up and the four steps, to the feed" do
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"), invited_by: admin,
                                               invitee_name: "Rosa Lind", note: "You rowed with us in 1996.")

    visit accept_invitation_path(token: invitation.token)
    expect(page).to have_css("h1", text: t("invitation_accepts.show.title_to", community: "Lakeside School"))
    expect(page).to have_css("blockquote", text: "You rowed with us in 1996.")
    expect_aaa_in_both_themes
    click_link t("invitation_accepts.show.register")

    visit magic_link_callback_path(token: request_magic_link("rosa@example.com"))
    fill_in t("magic_link_callbacks.new_registration.first_name_label"), with: "Rosa"
    fill_in t("magic_link_callbacks.new_registration.last_name_label"), with: "Lind"
    expect(page).to have_link(t("magic_link_callbacks.new_registration.code_of_conduct_link"), href: code_of_conduct_path)
    expect_aaa_in_both_themes
    check t("magic_link_callbacks.new_registration.code_of_conduct_label", app_name: app_name)
    click_button t("magic_link_callbacks.new_registration.submit")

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
    fill_in t("workspaces.joinings.profile.arrived_year"), with: "1997"
    fill_in t("workspaces.joinings.profile.left_year"), with: "1994"
    click_button t("workspaces.joinings.profile.finish", community: "Lakeside School")
    expect(page).to have_text(t("activerecord.errors.models.membership.attributes.left_year.before_arriving"))
    expect_aaa_in_both_themes
    fill_in t("workspaces.joinings.profile.arrived_year"), with: "1994"
    fill_in t("workspaces.joinings.profile.left_year"), with: "1997"
    within(find_field(t("workspaces.joinings.profile.arrived_year")).ancestor("div.space-y-3")) { check t("workspaces.joinings.profile.approximate") }
    click_button t("workspaces.joinings.profile.finish", community: "Lakeside School")

    expect(page).to have_text(t("workspaces.joinings.update.joined", community: "Lakeside School"))
    expect(page).to have_css("h2", text: t("workspaces.memories.index.just_joined.heading", community: "Lakeside School"))
    rosa = User.find_by!(email_address: "rosa@example.com")
    expect(rosa.memberships.find_by!(workspace: community)).to have_attributes(joining_step: nil, mention_setting: "okay", arrived_year: 1994, arrived_year_approximate: true)
    expect(rosa.code_of_conduct_acceptances.pluck(:workspace_id)).to contain_exactly(nil, community.id)
  end

  it "lets an admin write the welcome new members read first" do
    sign_in_via_form(admin)
    visit edit_workspace_settings_path(community)

    fill_in t("workspaces.settings.edit.welcome_label"), with: "Pull up a chair."
    expect_aaa_in_both_themes
    click_button t("workspaces.settings.edit.welcome_submit")

    expect(page).to have_text(t("workspaces.settings.update.success"))
    expect(community.reload.welcome).to eq("Pull up a chair.")
  end

  it "reads the code of conduct to anyone, in both themes" do
    visit code_of_conduct_path

    expect(page).to have_css("h1", text: t("code_of_conducts.show.heading", app_name: app_name))
    expect_aaa_in_both_themes
  end
end
