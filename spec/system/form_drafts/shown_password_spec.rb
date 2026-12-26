require "rails_helper"

RSpec.describe "A shown password in a form", type: :system do
  def name_of(action)
    I18n.t!("modelrails_ui.sensitive_input.button_label", action: I18n.t!("modelrails_ui.sensitive_input.#{action}"), label: "Password")
  end

  def open_form_with_a_shown_password
    sign_in_via_cookie(create(:user))
    visit draft_harness_path
    find_field("Password").click
    cdp_browser.keyboard.type("example-secret")
    click_button name_of("show")
    expect(page).to have_field("Password", type: "text", with: "example-secret")
  end

  it "is masked again before the form is sent, and comes back empty with an error" do
    open_form_with_a_shown_password
    page.execute_script(<<~JS)
      document.addEventListener("submit", () => { window.sentAs = document.getElementById("draft_password").type })
    JS

    click_button "Save"

    expect(page).to have_css("[role='alert']", text: "Title is invalid")
    expect(page.evaluate_script("window.sentAs")).to eq("password")
    expect(page).to have_field("Password", type: "password", with: "")
    expect(page).to have_button(name_of("show"))
  end

  it "never goes into the saved draft" do
    open_form_with_a_shown_password
    fill_in "Title", with: "Board minutes"
    wait_for_draft("harness-main")

    visit draft_harness_path
    within("#harness-main") { click_button I18n.t("form_draft.recover") }

    expect(page).to have_field("Title", with: "Board minutes")
    expect(page).to have_field("Password", type: "password", with: "")
  end
end
