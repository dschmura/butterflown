require "rails_helper"

RSpec.describe "sign_in_via_cookie", type: :system do
  it "signs the user in without loading a page" do
    sign_in_via_cookie(create(:user))

    expect(page.current_url).to eq("about:blank")
    visit settings_connected_accounts_path
    expect(page).to have_current_path(settings_connected_accounts_path)
    expect(page).to have_selector(:element, "h1", text: I18n.t("settings.pages.security.h1"))
  end

  it "starts a session as fresh as a real sign-in, so reauthentication gates stay open" do
    user = create(:user)

    sign_in_via_cookie(user)

    expect(user.sessions.sole).to have_attributes(
      last_active_at: be_within(5.seconds).of(Time.current),
      reauthenticated_at: be_within(5.seconds).of(Time.current)
    )
  end

  it "refuses a suspended user, as the app does" do
    expect { sign_in_via_cookie(create(:user, :suspended)) }.to raise_error(User::SuspendedError)
  end
end
