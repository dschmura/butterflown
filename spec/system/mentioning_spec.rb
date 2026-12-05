require "rails_helper"

RSpec.describe "Mentioning people", type: :system, community_members: true, taking_part: true do
  def more_members(count, community:)
    %w[Ben Dev Pat Rosa Sam Tess Uma Vik].first(count).each do |name|
      member_in(community, user: create(:user, first_name: name, last_name: "Lund"))
    end
  end

  it "mentions someone found by name, and the person approves it from My Butterflown" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author, body: "The spring regatta, in the rain.")
    cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

    more_members(8, community:)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)

    click_link I18n.t("workspaces.memories.actions.mention")
    expect(page).to have_css("h1", text: I18n.t("workspaces.memories.mentions.index.heading"))
    fill_in I18n.t("workspaces.memories.people_filter.label"), with: "clé"
    expect(page).to have_css("[role=status]", text: I18n.t("workspaces.memories.people_filter.shown_one"))
    expect(page).to have_no_field("Ben Lund", type: "radio")
    expect_aaa_in_both_themes
    find_field(I18n.t("workspaces.memories.people_filter.label")).send_keys(:enter)
    expect(page).to have_no_css("[data-slot='error-summary']")
    expect(page).to have_field("Cleo Park", type: "radio")
    expect(page).to have_no_field("Ben Lund", type: "radio")
    expect(Mention.count).to eq(0)
    choose "Cleo Park"
    click_button I18n.t("workspaces.memories.mentions.index.form.submit")
    expect(page).to have_text(I18n.t("workspaces.memories.mentions.create.asked", name: "Cleo Park"))

    Capybara.reset_session!
    sign_in_via_form(cleo)
    visit home_path
    within("[data-home-section='mentions']") { click_link I18n.t("homes.needs_you.mentions.answer") }
    expect(page).to have_css("[data-mentions-section='pending'] [data-mention]")
    expect_aaa_in_both_themes
    within("[data-mentions-section='pending']") { click_button I18n.t("mentions.index.answers.approve") }
    expect(page).to have_css("#mentions-approved-heading:focus")
    expect(page).to have_css("[data-mentions-section='approved']", text: "The spring regatta, in the rain.")
    expect_aaa_in_both_themes

    visit workspace_memory_path(community, memory)
    expect(page).to have_text(I18n.t("workspaces.memories.with", names: "Cleo Park"))
  end

  it "asks before an author's mention lets someone see a memory, and shows a refusal in plain words" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

    named = community_memory(community, author, body: "Just us two.", visibility: "specific_people", person_ids: [ member_in(community).id ])
    sign_in_via_form(author)
    visit workspace_memory_mentions_path(community, named)

    click_button I18n.t("workspaces.memories.mentions.index.form.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus", text: I18n.t("workspaces.memories.mentions.create.choose_someone"))
    expect_aaa_in_both_themes

    choose "Cleo Park"
    click_button I18n.t("workspaces.memories.mentions.index.form.submit")
    expect(page).to have_css("h1:focus", text: I18n.t("workspaces.memories.mentions.new.heading", name: "Cleo Park"))
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.mentions.new.confirm", name: "Cleo Park")
    expect(page).to have_text(I18n.t("workspaces.memories.mentions.create.asked", name: "Cleo Park"))
  end

  it "chooses how mentions work, community by community" do
    community = lakeside
    cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

    sign_in_via_form(cleo)
    visit edit_settings_mention_settings_path

    within("[data-mention-setting='#{community.id}']") { choose I18n.t("settings.mention_settings.edit.okay") }
    expect_aaa_in_both_themes
    click_button I18n.t("settings.mention_settings.edit.save")

    expect(page).to have_text(I18n.t("settings.mention_settings.update.saved"))
    expect(community.memberships.find_by(user: cleo).mention_setting).to eq("okay")
  end

  it "searches the people a memory is shared with, keeping a ticked person ticked" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

    more_members(8, community:)
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    choose I18n.t("workspaces.memories.form.visibility.specific_people")
    check "Ben Lund"

    fill_in I18n.t("workspaces.memories.people_filter.label"), with: "park"
    expect(page).to have_field("Cleo Park", type: "checkbox")
    expect(page).to have_no_field("Ben Lund", type: "checkbox")
    fill_in I18n.t("workspaces.memories.people_filter.label"), with: "nobody"
    expect(page).to have_text(I18n.t("workspaces.memories.people_filter.empty"))
    expect_aaa_in_both_themes
    fill_in I18n.t("workspaces.memories.people_filter.label"), with: ""

    expect(page).to have_checked_field("Ben Lund")
  end
end
