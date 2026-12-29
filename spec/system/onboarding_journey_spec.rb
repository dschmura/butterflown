# frozen_string_literal: true

require "rails_helper"

# Posture must be :none for the real server thread, so we mutate the shared
# Rails.configuration value and restore it after each example.
# (RSpec mocks do not cross into the Capybara/Playwright server thread.)
RSpec.describe "Onboarding journey", type: :system do
  around do |example|
    original = Rails.configuration.x.tenancy.onboarding
    Rails.configuration.x.tenancy.onboarding = :none
    example.run
    Rails.configuration.x.tenancy.onboarding = original
  end

  # The wizard needs the global owner and member roles; the zero-workspace user
  # comes from a trait that suppresses the auto-workspace callback.
  def sign_in_newcomer
    Role.system_default!("owner")
    Role.system_default!("member")
    create(:user, :with_zero_workspaces).tap { |user| sign_in_via_cookie(user) }
  end

  describe "happy path: workspace → invite → workspace home" do
    it "walks both wizard steps and lands on the workspace home" do
      user = sign_in_newcomer
      axe_options = { runOnly: { type: "tag", values: [ "wcag2aaa" ] } }

      # OnboardingsController#show is the dispatcher: it resolves the current step
      # and redirects. A zero-workspace user lands on the workspace step.
      visit onboarding_path
      expect(page).to have_current_path(new_onboarding_workspace_path)

      # --- Step 1: Name your workspace ---
      expect(page).to have_text(I18n.t("onboarding.workspaces.new.title"))
      expect_aaa_in_both_themes(axe_options)

      fill_in I18n.t("onboarding.workspaces.new.name_label"), with: "Acme Co"
      click_button I18n.t("onboarding.workspaces.new.submit")

      # --- Step 2: Invite your team ---
      expect(page).to have_current_path(new_onboarding_team_path)
      expect(page).to have_text(I18n.t("onboarding.teams.new.title"))
      expect_aaa_in_both_themes(axe_options)

      fill_in I18n.t("onboarding.teams.new.emails_label"), with: "sam@example.com"
      click_button I18n.t("onboarding.teams.new.submit")

      # --- Landing: workspace home ---
      workspace = user.reload.workspaces.kept.first
      expect(page).to have_current_path(workspace_path(workspace))
      expect(page).to have_link(href: new_workspace_memory_path(workspace))
      expect(user.reload.onboarded?).to be(true)
    end
  end

  describe "skip path: workspace → skip invite → workspace home" do
    it "lands on the workspace home without sending invitations" do
      user = sign_in_newcomer

      visit onboarding_path

      fill_in I18n.t("onboarding.workspaces.new.name_label"), with: "Skip Co"
      click_button I18n.t("onboarding.workspaces.new.submit")

      # Skip the invite step entirely via the "Skip for now" button.
      expect(page).to have_current_path(new_onboarding_team_path)
      click_button I18n.t("onboarding.teams.new.skip")

      workspace = user.reload.workspaces.kept.first
      expect(page).to have_current_path(workspace_path(workspace))
      expect(user.reload.onboarded?).to be(true)
    end
  end
end
