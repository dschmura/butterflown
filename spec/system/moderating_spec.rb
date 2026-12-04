require "rails_helper"

# An admin's day: the queue, an item, finding out who wrote an anonymous memory, a member's record and the audit
# log, each AAA in both themes. /docs/developer/moderation
RSpec.describe "Moderating", type: :system, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:pat) { person_in(community, "Pat", "Lind", :admin) }
  let(:sam) { person_in(community, "Sam", "Hale", :admin) }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }

  before { sam }

  it "answers a flag from the queue, and finds it in the audit log" do
    flag = Flag.create!(flaggable: community_memory(community, ana, body: "The regatta, the year it rained."), flagger: ben,
      reason: "It mocks a teacher by name.")
    sign_in_via_form(pat)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.moderation")
    expect(page).to have_css("h1", text: I18n.t("workspaces.moderations.show.heading"))
    expect_aaa_in_both_themes

    click_link I18n.t("workspaces.moderations.show.flags.item.memory", whose: "Ana Ruiz's", date: I18n.l(flag.created_at.to_date, format: :long))
    expect(page).to have_css("[data-reason]", text: "It mocks a teacher by name.")
    expect_aaa_in_both_themes

    click_button I18n.t("workspaces.moderation.outcome.submit")
    expect(page).to have_css("#outcome-error:not(:empty)")
    expect_aaa_in_both_themes
    choose I18n.t("workspaces.moderation.outcome.kept")
    expect(page).to have_checked_field(I18n.t("workspaces.moderation.outcome.kept"))
    click_button I18n.t("workspaces.moderation.outcome.submit")

    expect(page).to have_text(I18n.t("workspaces.moderation.answered", outcome: "kept"))
    expect(page).to have_css("[data-queue-empty]")
    click_link I18n.t("workspaces.moderations.show.audit_log")
    expect(page).to have_css("[data-audit-entry='flag.resolved']", text: "Pat Lind")
    expect_aaa_in_both_themes
  end

  it "finds out who wrote an anonymous memory, with a reason, and sees the name on the item alone" do
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "It accuses someone.")
    sign_in_via_form(pat)
    visit workspace_moderation_flag_path(community, flag)

    expect(page).to have_css("h1", text: I18n.t("workspaces.moderation.flags.show.heading.memory", whose: "an anonymous"))
    click_link I18n.t("workspaces.moderation.more.reveal")
    expect(page).to have_css("h1", text: I18n.t("workspaces.moderation.reveals.heading"))
    expect_aaa_in_both_themes

    fill_in I18n.t("workspaces.moderation.reveals.reason"), with: "To ask them to take the name out."
    click_button I18n.t("workspaces.moderation.reveals.submit")

    expect(page).to have_css("[data-revealed]", text: "Ana Ruiz")
    expect_aaa_in_both_themes
  end

  it "opens a member's record from the People screen, changes their preset and removes them for cause" do
    ana
    sign_in_via_form(pat)
    visit workspace_members_path(community)

    find("a[aria-label=\"#{I18n.t("workspaces.members.index.record_aria", name: "Ana Ruiz")}\"]").click
    expect(page).to have_css("h1", text: "Ana Ruiz")
    expect_aaa_in_both_themes

    choose I18n.t("workspaces.members.records.show.presets.reader.name")
    expect(page).to have_checked_field(I18n.t("workspaces.members.records.show.presets.reader.name"))
    click_button I18n.t("workspaces.members.records.show.preset_submit")
    expect(page).to have_text(I18n.t("workspaces.members.presets.update.changed", name: "Ana Ruiz", preset: "Reader"))

    click_link I18n.t("workspaces.members.records.show.remove_for_cause", name: "Ana Ruiz")
    expect(page).to have_css("h1", text: I18n.t("workspaces.members.removal_for_causes.new.heading", name: "Ana Ruiz"))
    click_button I18n.t("workspaces.members.removal_for_causes.new.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect_aaa_in_both_themes

    fill_in I18n.t("workspaces.members.removal_for_causes.new.reason"), with: "Threats to Ben."
    click_button I18n.t("workspaces.members.removal_for_causes.new.submit")
    expect(page).to have_text(I18n.t("workspaces.members.removal_for_causes.create.removed", name: "Ana Ruiz"))
    expect(page).to have_css("[data-place]", text: I18n.t("workspaces.members.records.show.removed_for_cause"))
    expect_aaa_in_both_themes
  end
end
