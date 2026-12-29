require "rails_helper"

# The rules of an email change are spec/requests/settings/{profiles,email_confirmations}_spec.rb.
# This is the journey through the real form and the cancel link, which Turbo turns into a DELETE.
RSpec.describe "Email change", type: :system do
  it "starts a change from the profile form, shows it pending, and cancels it" do
    user = create(:user)
    sign_in_via_cookie(user)
    visit edit_settings_profile_path

    fill_in I18n.t("settings.profiles.edit.email_label"), with: "new@example.com"
    click_button I18n.t("settings.profiles.edit.submit")
    expect(page).to have_text(I18n.t("settings.profiles.edit.pending_email_notice", email: "new@example.com"))
    expect_aaa_in_both_themes

    click_link I18n.t("settings.profiles.edit.cancel_email_change")

    expect(page).to have_text(I18n.t("settings.email_confirmations.destroy.cancelled"))
    expect(page).to have_no_text("new@example.com")
    expect(user.reload.pending_email).to be_nil
  end

  context "when it's time to confirm it's you" do
    def try_to_change_the_email_of(user, first_name: "Dana")
      sign_in_via_cookie(user)
      user.sessions.update_all(reauthenticated_at: 1.hour.ago)
      visit edit_settings_profile_path
      fill_in I18n.t("settings.profiles.edit.first_name_label"), with: first_name
      fill_in I18n.t("settings.profiles.edit.email_label"), with: "new@example.com"
      click_button I18n.t("settings.profiles.edit.submit")
      expect(page).to have_field(I18n.t("settings.reauthentications.new.code_label"))
    end

    def confirm_with_a_code(user)
      fill_in I18n.t("settings.reauthentications.new.code_label"), with: ReauthenticationChallenge.issue_for(user)
      click_button I18n.t("settings.reauthentications.new.code_submit")
      expect(page).to have_text(I18n.t("settings.reauthentications.create.confirmed"))
    end

    it "brings back what was typed, unsaved, and saves it on one press" do
      user = create(:user, :passwordless, first_name: "Sam")
      try_to_change_the_email_of(user)

      confirm_with_a_code(user)

      expect(page).to have_field(I18n.t("settings.profiles.edit.first_name_label"), with: "Dana")
      expect(page).to have_field(I18n.t("settings.profiles.edit.email_label"), with: "new@example.com")
      expect(user.reload).to have_attributes(first_name: "Sam", pending_email: nil)
      click_button I18n.t("settings.profiles.edit.submit")
      expect(page).to have_text(I18n.t("settings.profiles.edit.pending_email_notice", email: "new@example.com"))
      expect(user.reload.first_name).to eq("Dana")
    end

    it "brings nothing back to someone who left without confirming" do
      user = create(:user, :passwordless, first_name: "Sam")
      try_to_change_the_email_of(user)

      visit edit_settings_profile_path

      expect(page).to have_field(I18n.t("settings.profiles.edit.first_name_label"), with: "Sam")
      expect(page).to have_field(I18n.t("settings.profiles.edit.email_label"), with: user.email_address)
    end

    it "still asks to confirm when what was typed is too long for the session cookie" do
      user = create(:user, :passwordless, first_name: "Sam")
      try_to_change_the_email_of(user, first_name: "x" * 5_000)

      confirm_with_a_code(user)

      expect(page).to have_field(I18n.t("settings.profiles.edit.first_name_label"), with: "Sam")
    end
  end
end
