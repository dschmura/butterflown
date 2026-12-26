# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Sensitive input component", type: :system do
  def name_of(action, label)
    I18n.t!("modelrails_ui.sensitive_input.button_label", action: I18n.t!("modelrails_ui.#{action}"), label: label)
  end

  def show(label) = name_of("sensitive_input.show", label)
  def hide(label) = name_of("sensitive_input.hide", label)

  def focused_name = cdp_evaluate("document.activeElement.ariaLabel ?? document.activeElement.name")

  def answer_clipboard_with(answer)
    page.execute_script(<<~JS)
      window.copied = []
      Object.defineProperty(navigator, "clipboard", { configurable: true, value: {
        writeText: (text) => { window.copied.push(text); return Promise.#{answer} }
      } })
    JS
  end

  { "default" => "Password", "copyable" => "API key", "in_a_form_field" => "API key" }.each do |scenario, label|
    it "#{scenario} passes AAA in both themes, masked and shown" do
      visit "/rails/view_components/ui/sensitive_input_component/#{scenario}"
      expect(page).to have_field(label, type: "password")
      expect_aaa_in_both_themes(include: [ "body" ])

      click_button show(label)

      expect(page).to have_field(label, type: "text")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  %w[Enter Space].each do |key|
    it "shows and masks it with #{key}, and focus stays on the button" do
      visit "/rails/view_components/ui/sensitive_input_component/default"
      find_field("Password").click
      cdp_browser.keyboard.type("s3cret")
      cdp_press("Tab")
      expect(focused_name).to eq(show("Password"))

      cdp_press(key)

      expect(page).to have_field("Password", type: "text", with: "s3cret")
      expect(focused_name).to eq(hide("Password"))
      expect(ax_name("button[aria-controls]")).to eq(hide("Password"))

      cdp_press(key)

      expect(page).to have_field("Password", type: "password", with: "s3cret")
      expect(focused_name).to eq(show("Password"))
    end
  end

  it "leaves the cursor where someone was typing when the mouse shows it" do
    visit "/rails/view_components/ui/sensitive_input_component/default"
    find_field("Password").click
    cdp_browser.keyboard.type("s3cret")
    2.times { cdp_press("ArrowLeft") }

    click_button show("Password")
    cdp_browser.keyboard.type("X")

    expect(page).to have_field("Password", type: "text", with: "s3crXet")
  end

  it "copies the value without showing it, and says so" do
    visit "/rails/view_components/ui/sensitive_input_component/copyable"
    answer_clipboard_with("resolve()")

    click_button name_of("copy.action", "API key")

    expect(page).to have_css("[role='status']", exact_text: I18n.t!("modelrails_ui.copy.copied", label: "API key"))
    expect(page.evaluate_script("window.copied")).to eq([ "example-key-0000" ])
    expect(page).to have_field("API key", type: "password")
  end

  it "says what to do when the copy fails, without the value in the message" do
    visit "/rails/view_components/ui/sensitive_input_component/copyable"
    answer_clipboard_with("reject(new Error('denied'))")

    click_button name_of("copy.action", "API key")

    expect(page).to have_css("[role='alert']", exact_text: I18n.t!("modelrails_ui.sensitive_input.copy_failed", label: "API key"))
    expect(page).to have_no_text("example-key-0000")
  end

  it "keeps what someone typed, and keeps it shown, when the page refreshes itself" do
    visit "/rails/view_components/ui/sensitive_input_component/default"
    find_field("Password").click
    cdp_browser.keyboard.type("s3cret")
    click_button show("Password")

    refresh_this_page

    expect(page).to have_field("Password", type: "text", with: "s3cret")
    expect(page).to have_button(hide("Password"))
  end

  it "is empty and masked again after the Back button" do
    visit "/rails/view_components/ui/sensitive_input_component/default"
    find_field("Password").click
    cdp_browser.keyboard.type("s3cret")
    click_button show("Password")

    leave_and_come_back

    expect(page).to have_button(show("Password"))
    expect(page).to have_field("Password", type: "password", with: "")
  end
end
