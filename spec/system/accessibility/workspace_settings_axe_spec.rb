# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workspace settings section — AAA", type: :system do
  it "Profile settings page is axe-clean at AAA (both themes)" do
    workspace = create(:workspace, name: "Acme", max_members: 50)
    sign_in_new_owner_of(workspace)
    visit edit_workspace_path(workspace)
    expect_aaa_in_both_themes(axe_options)
  end

  it "Members page is axe-clean at AAA (both themes)" do
    workspace = create(:workspace, name: "Acme", max_members: 50)
    sign_in_new_owner_of(workspace)
    visit workspace_members_path(workspace)
    expect_aaa_in_both_themes(axe_options)
  end

  it "Limits & Plan page is axe-clean at AAA (both themes)" do
    workspace = create(:workspace, name: "Acme", max_members: 50)
    sign_in_new_owner_of(workspace)
    visit edit_workspace_settings_path(workspace)
    expect_aaa_in_both_themes(axe_options)
  end

  it "Invite screen is axe-clean at AAA (both themes)" do
    workspace = create(:workspace, name: "Acme", max_members: 50)
    sign_in_new_owner_of(workspace)
    visit new_workspace_invitation_path(workspace)
    expect_aaa_in_both_themes(axe_options)
  end

  describe "open-link join link (hashed at rest → show-once)" do
    it "show-once reveal state is axe-clean at AAA (both themes)" do
      permit_open_join_links

      workspace = create(:workspace, :open_link, name: "Acme", max_members: 50)
      sign_in_new_owner_of(workspace)
      visit edit_workspace_settings_path(workspace)
      click_button I18n.t("workspaces.settings.join_policy.generate")
      expect(page).to have_text(I18n.t("workspaces.settings.join_policy.show_once_warning_lead"))
      expect_aaa_in_both_themes(axe_options)
    end

    it "masked steady state is axe-clean at AAA (both themes)" do
      permit_open_join_links

      workspace = create(:workspace, :open_link, name: "Acme", max_members: 50)
      user = sign_in_new_owner_of(workspace)
      create(:workspace_join_link, workspace: workspace, created_by: user)
      visit edit_workspace_settings_path(workspace)
      expect(page).to have_text(I18n.t("workspaces.settings.join_policy.masked_help"))
      expect_aaa_in_both_themes(axe_options)
    end

    # #952: expiry is conveyed in words inside <time datetime>, never by colour
    # alone, and the expiry paragraph is the aria-describedby target for both
    # the rotate button and the masked stub.
    it "shows the live link's expiry in a time[datetime], wired to the rotate button and masked stub, and is axe-clean at AAA (both themes)" do
      permit_open_join_links

      workspace = create(:workspace, :open_link, name: "Acme", max_members: 50)
      user = sign_in_new_owner_of(workspace)
      link = create(:workspace_join_link, workspace: workspace, created_by: user)
      visit edit_workspace_settings_path(workspace)

      expect(page).to have_css(
        "p#join_link_expiry time[datetime='#{link.reload.expires_at.iso8601}']",
        text: I18n.l(link.expires_at, format: :long)
      )
      expect(page).to have_css("div[aria-describedby='join_link_expiry']")
      expect(find_button(I18n.t("workspaces.settings.join_policy.rotate"))[:"aria-describedby"])
        .to eq("join_link_expiry")

      expect_aaa_in_both_themes(axe_options)
    end

    it "shows the expired message in words (no colour cue) for a lapsed link, and is axe-clean at AAA (both themes)" do
      permit_open_join_links

      workspace = create(:workspace, :open_link, name: "Acme", max_members: 50)
      user = sign_in_new_owner_of(workspace)
      create(:workspace_join_link, workspace: workspace, created_by: user)
      travel_to 8.days.from_now do
        visit edit_workspace_settings_path(workspace)

        expect(page).to have_css("#join_link_expiry", text: I18n.t("workspaces.settings.join_policy.expired"))
        expect(page).not_to have_css("#join_link_expiry time")

        expect_aaa_in_both_themes(axe_options)
      end
    end
  end
end
