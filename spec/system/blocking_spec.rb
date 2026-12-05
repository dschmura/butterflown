require "rails_helper"

# Blocking someone from their page, choosing whether the admins should know, and lifting it from Settings; and being
# asked once about someone blocked elsewhere. /docs/developer/blocks
RSpec.describe "Blocking", type: :system, community_members: true, taking_part: true do
  it "blocks someone in every community from their page, then declines to tell the admins" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    choir = community_with(ana, ben)
    sign_in_via_form(ana)
    visit workspace_person_path(community, membership_of(ben, community))

    expect(page).to have_css("h1", text: "Ben Okafor")
    click_link I18n.t("workspaces.people.show.block", name: "Ben Okafor")
    expect(page).to have_css("h1", text: I18n.t("workspaces.people.blocks.new.heading", name: "Ben Okafor"))
    expect_aaa_in_both_themes
    check I18n.t("workspaces.people.blocks.new.everywhere", name: "Ben Okafor")
    expect(page).to have_checked_field(I18n.t("workspaces.people.blocks.new.everywhere", name: "Ben Okafor"))
    click_button I18n.t("workspaces.people.blocks.new.submit", name: "Ben Okafor")

    expect(page).to have_css("[data-blocked-line]", text: I18n.t("workspaces.people.block_reports.new.blocked", name: "Ben Okafor"))
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.people.block_reports.new.decline")

    expect(page).to have_text(I18n.t("workspaces.people.block_reports.create.declined"))
    expect(page).to have_css("h2", text: I18n.t("workspaces.people.show.blocked_everywhere", name: "Ben Okafor"))
    expect_aaa_in_both_themes
    expect(BlockReport.count).to eq(0)
    expect(Block.sole).to have_attributes(workspace: community, everywhere: true)
    expect(BlockPrompt.due_for(ana, choir)).to be_empty
  end

  it "keeps the blocked person's memories out of the feed, and unblocks from Settings" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    community_memory(community, ben, body: "The boathouse at dawn.")
    community_memory(community, person_in(community, "Cleo", "Marsh"), body: "The regatta, in the rain.")
    Block.create!(workspace: community, blocker: ana, blocked: ben)
    sign_in_via_form(ana)

    visit workspace_path(community)
    expect(page).to have_css("[data-memory-card]", text: "The regatta, in the rain.")
    expect(page).to have_no_text("The boathouse at dawn.")

    visit settings_blocks_path
    expect(page).to have_css("[data-block-name]", text: "Ben Okafor")
    expect_aaa_in_both_themes
    within("[data-block]", text: "Ben Okafor") { click_button I18n.t("settings.blocks.index.unblock") }

    expect(page).to have_text(I18n.t("settings.blocks.destroy.unblocked", name: "Ben Okafor"))
    expect(page).to have_text(I18n.t("settings.blocks.index.none"))
    expect(Block.count).to eq(0)
  end

  it "tells the admins after blocking, choosing a reason, and is told to choose one first" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    person_in(community, "Pat", "Lind", :admin)
    Block.create!(workspace: community, blocker: ana, blocked: ben)
    sign_in_via_form(ana)
    visit new_workspace_person_block_report_path(community, membership_of(ben, community))

    expect(page).to have_css("h1", text: I18n.t("workspaces.people.block_reports.new.heading"))
    click_button I18n.t("workspaces.people.block_reports.new.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(page).to have_text(I18n.t("activerecord.errors.models.block_report.attributes.reason.inclusion"))
    expect_aaa_in_both_themes
    choose I18n.t("workspaces.people.block_reports.new.reasons.unwanted_contact")
    expect(page).to have_checked_field(I18n.t("workspaces.people.block_reports.new.reasons.unwanted_contact"))
    click_button I18n.t("workspaces.people.block_reports.new.submit")

    expect(page).to have_text(I18n.t("workspaces.people.block_reports.create.sent", name: "Ben Okafor"))
    expect(BlockReport.sole.reason).to eq("unwanted_contact")
  end

  describe "asked once on the community's home about someone blocked elsewhere" do
    it "blocks them here too" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      Block.create!(workspace: community_with(ana, ben), blocker: ana, blocked: ben)
      sign_in_via_form(ana)
      visit workspace_path(community)
      expect(page).to have_css("[data-block-prompt] h2", text: I18n.t("workspaces.memories.block_prompts.heading", name: "Ben Okafor"))

      expect_aaa_in_both_themes
      click_button I18n.t("workspaces.memories.block_prompts.block", name: "Ben Okafor")

      expect(page).to have_text(I18n.t("workspaces.block_prompts.create.blocked", name: "Ben Okafor"))
      expect(page).to have_no_css("[data-block-prompt]")
      expect(Block.where(workspace: community, blocker: ana, blocked: ben)).to exist
    end

    it "leaves them unblocked here, and doesn't ask again" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      Block.create!(workspace: community_with(ana, ben), blocker: ana, blocked: ben)
      sign_in_via_form(ana)
      visit workspace_path(community)
      expect(page).to have_css("[data-block-prompt] h2", text: I18n.t("workspaces.memories.block_prompts.heading", name: "Ben Okafor"))

      click_button I18n.t("workspaces.memories.block_prompts.keep")

      expect(page).to have_text(I18n.t("workspaces.block_prompts.create.kept", name: "Ben Okafor"))
      expect(page).to have_no_css("[data-block-prompt]")
      expect(Block.where(workspace: community)).to be_empty
      visit workspace_path(community)
      expect(page).to have_css("h1", text: "Lakeside School")
      expect(page).to have_no_css("[data-block-prompt]")
    end
  end
end
