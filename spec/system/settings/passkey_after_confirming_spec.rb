require "rails_helper"

RSpec.describe "Adding a passkey when it's time to confirm", type: :system do
  it "asks for the code at once, then brings back the nickname and finishes on one press" do
    user = create(:user, :passwordless)

    with_virtual_authenticator do
      sign_in_via_form(user)
      user.sessions.update_all(reauthenticated_at: 1.hour.ago)
      visit settings_passkeys_path
      fill_in I18n.t("settings.passkeys.index.nickname_label"), with: "Kitchen laptop"
      click_button I18n.t("settings.passkeys.index.add_button")

      expect(page).to have_field(I18n.t("settings.reauthentications.new.code_label"))
      expect_aaa_in_both_themes(axe_options)
      fill_in I18n.t("settings.reauthentications.new.code_label"), with: ReauthenticationChallenge.issue_for(user)
      click_button I18n.t("settings.reauthentications.new.code_submit")

      expect(page).to have_text(I18n.t("settings.reauthentications.create.confirmed"))
      expect(page).to have_field(I18n.t("settings.passkeys.index.nickname_label"), with: "Kitchen laptop")
      expect(page).to have_css("button:focus", text: I18n.t("settings.passkeys.index.add_button"))
      click_button I18n.t("settings.passkeys.index.add_button")

      expect(page).to have_css("li", text: "Kitchen laptop", wait: 15)
      expect(user.webauthn_credentials.kept.count).to eq(1)
    end
  end
end
