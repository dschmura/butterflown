require "rails_helper"

# Which doc each audience sees is spec/requests/docs_notifications_audience_spec.rb; this audits
# the pages no other system spec renders: both notifications docs and a developer-mode index.
RSpec.describe "Docs notifications audience", type: :system do
  it "renders both notifications docs and a developer-mode index AAA-clean in both themes" do
    reader = create(:user)
    reader.create_preferences!(docs_mode: "developer")
    sign_in_via_cookie(reader)

    visit "/docs"
    expect(page).to have_link("Notifications — Technical Reference")
    expect_aaa_in_both_themes

    visit "/docs/developer/notifications"
    expect(page).to have_css("article h1", text: "Notifications — Technical Reference")
    expect_aaa_in_both_themes

    visit "/docs/user/notifications"
    expect(page).to have_css("article h1", exact_text: "Notifications")
    expect_aaa_in_both_themes
  end
end
