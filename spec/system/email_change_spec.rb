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
end
