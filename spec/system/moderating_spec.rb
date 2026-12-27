require "rails_helper"

# An admin's day: the queue, an item, finding out who wrote an anonymous memory, a member's record and the audit
# log, each AAA in both themes. /docs/developer/moderation
RSpec.describe "Moderating", type: :system, community_members: true, taking_part: true do
  it "answers a flag from the queue, and finds it in the audit log" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    flag = flag_on(memory, by: ben)
    # Kept, so the browser's own zone isn't taken and the day below is the same at any hour.
    (pat.preferences || pat.create_preferences!).update!(timezone: "UTC")
    sign_in_via_form(pat)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.moderation")
    expect(page).to have_css("h1", text: I18n.t("workspaces.moderations.show.heading"))
    expect_aaa_in_both_themes

    click_link I18n.t("workspaces.moderations.show.flags.item.memory", whose: "Ana Ruiz's", date: I18n.l(flag.created_at.to_date, format: :long))
    expect(page).to have_css("[data-reason]", text: "It mocks a teacher by name.")
    expect_aaa_in_both_themes

    click_button I18n.t("workspaces.moderation.outcome.kept")
    expect(page).to have_text(I18n.t("workspaces.moderation.answered", outcome: "kept"))
    expect(page).to have_css("[data-queue-empty]")

    click_link I18n.t("workspaces.moderations.show.audit_log")
    expect(page).to have_css("[data-audit-entry='flag.resolved']", text: "Pat Lind")
    expect_aaa_in_both_themes
  end

  it "asks for a reason before finding out who wrote an anonymous memory, then shows the name on the item alone" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = flag_on(anonymous, by: ben)
    sign_in_via_form(pat)
    visit workspace_moderation_flag_path(community, flag)

    expect(page).to have_css("h1", text: I18n.t("workspaces.moderation.flags.show.heading.memory", whose: "an anonymous"))
    click_link I18n.t("workspaces.moderation.more.reveal")
    expect(page).to have_css("h1", text: I18n.t("workspaces.moderation.reveals.heading"))
    click_button I18n.t("workspaces.moderation.reveals.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect_aaa_in_both_themes

    fill_in I18n.t("workspaces.moderation.reveals.reason"), with: "To ask them to take the name out."
    click_button I18n.t("workspaces.moderation.reveals.submit")
    expect(page).to have_css("[data-revealed]", text: "Ana Ruiz")
    expect_aaa_in_both_themes
  end

  it "opens a member's record from the People screen" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    flag_on(memory, by: ben)
    sign_in_via_form(pat)
    visit workspace_members_path(community)

    find("a[aria-label=\"#{I18n.t('workspaces.members.index.record_aria', name: 'Ana Ruiz')}\"]").click
    expect(page).to have_css("h1", text: "Ana Ruiz")
    expect(page).to have_css("[data-history-flag]")
    expect_aaa_in_both_themes
  end

  it "moves a member to another preset, landing on the record with the change said" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ana_here = membership_of(ana, community)

    sign_in_via_form(pat)
    visit workspace_member_record_path(community, ana_here)

    choose I18n.t("workspaces.members.records.show.presets.reader.name")
    expect(page).to have_checked_field(I18n.t("workspaces.members.records.show.presets.reader.name"))
    click_button I18n.t("workspaces.members.records.show.preset_submit")

    expect(page).to have_text(I18n.t("workspaces.members.presets.update.changed", name: "Ana Ruiz", preset: "Reader"))
    expect(page).to have_css("[data-record-heading]:focus")
    expect_aaa_in_both_themes
  end

  it "asks for a reason before removing for cause, then removes them" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ana_here = membership_of(ana, community)

    sign_in_via_form(pat)
    visit new_workspace_member_removal_for_cause_path(community, ana_here)

    click_button I18n.t("workspaces.members.removal_for_causes.new.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect_aaa_in_both_themes

    fill_in I18n.t("workspaces.members.removal_for_causes.new.reason"), with: "Threats to Ben."
    click_button I18n.t("workspaces.members.removal_for_causes.new.submit")
    expect(page).to have_css("[data-place]", text: I18n.t("workspaces.members.records.show.removed_for_cause"))
    expect(page).to have_css("[data-record-heading]:focus")
    expect_aaa_in_both_themes
  end

  it "asks the admin to tick that they understand before deleting everything someone posted" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ana_here = membership_of(ana, community)

    community_memory(community, ana, body: "The boathouse.", anonymous: true)
    ana_here.remove_for_cause!(by: sam, reason: "Threats to Ben.")
    sign_in_via_form(pat)
    visit new_workspace_member_memory_clearing_path(community, ana_here)

    click_button I18n.t("workspaces.members.memory_clearings.new.submit", name: "Ana Ruiz")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect_aaa_in_both_themes

    check I18n.t("workspaces.members.memory_clearings.new.understood")
    expect(page).to have_checked_field(I18n.t("workspaces.members.memory_clearings.new.understood"))
    click_button I18n.t("workspaces.members.memory_clearings.new.submit", name: "Ana Ruiz")
    expect(page).to have_text(I18n.t("workspaces.members.memory_clearings.create.cleared", name: "Ana Ruiz"))
    expect(page).to have_css("[data-record-heading]:focus")
    expect_aaa_in_both_themes
  end
end
