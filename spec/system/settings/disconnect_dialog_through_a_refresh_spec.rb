require "rails_helper"

RSpec.describe "Disconnecting an account while another one is connected in a second tab", type: :system do
  it "keeps the open dialog open, and it still closes" do
    user = create(:user)
    google = create(:authentication, :google, :verified, user: user)
    message = I18n.t("settings.connected_accounts.index.disconnect_message", provider: google.display_provider, email: google.email)
    sign_in_via_cookie(user)
    open_subscribed_page settings_connected_accounts_path
    click_button I18n.t("settings.connected_accounts.index.disconnect_action_aria_label", provider: google.display_provider)
    expect(page).to have_css("dialog:modal", text: message)

    github = create(:authentication, :github, :verified, user: user)

    expect(page).to have_css("main li", text: github.display_provider, visible: :all, wait: 15)
    expect(page).to have_css("dialog:modal", text: message)
    click_button I18n.t("modals.cancel")
    expect(page).to have_no_css("dialog:modal", visible: :all)
  end
end
