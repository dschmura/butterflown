# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A form draft on offer", type: :system do
  def leave_a_draft(words)
    user = create(:user)
    sign_in_via_cookie(user)
    visit "/draft_harness"
    fill_in "Title", with: words
    wait_for_draft("harness-main")
    user
  end

  def come_back
    visit "/draft_harness"
    within("#harness-main") { expect(page).to have_button(I18n.t!("form_draft.recover")) }
  end

  def answer_with(choice)
    within("#harness-main") { click_button I18n.t!("form_draft.#{choice}") }
  end

  def stored_draft(user)
    page.evaluate_script("localStorage.getItem(arguments[0])", draft_storage_key(user, "harness-main"))
  end

  it "is still there to recover after someone types over the form" do
    leave_a_draft("Half a thought")
    come_back

    fill_in "Title", with: "Something else"
    wait_out_draft_autosave_window
    answer_with("recover")

    expect(page).to have_field("Title", with: "Half a thought")
  end

  it "is offered again after someone types over the form and leaves" do
    leave_a_draft("Half a thought")
    come_back

    fill_in "Title", with: "Something else"
    page.execute_script("Turbo.visit('/draft_harness')")
    expect(page).to have_field("Title", with: "")
    within("#harness-main") { expect(page).to have_button(I18n.t!("form_draft.recover")) }
    answer_with("recover")

    expect(page).to have_field("Title", with: "Half a thought")
  end

  it "gives way to what was typed meanwhile once it is discarded" do
    leave_a_draft("Half a thought")
    come_back
    fill_in "Title", with: "Something else"
    wait_out_draft_autosave_window

    answer_with("discard")
    wait_for_draft("harness-main")
    come_back
    answer_with("recover")

    expect(page).to have_field("Title", with: "Something else")
  end

  it "leaves nothing behind when it is discarded and nothing was typed" do
    user = leave_a_draft("Half a thought")
    come_back

    answer_with("discard")
    wait_out_draft_autosave_window

    expect(stored_draft(user)).to be_nil
  end

  it "stays on offer when the server refuses what was typed over it" do
    leave_a_draft("Half a thought")
    come_back
    fill_in "Title", with: "Something else"

    within("#harness-main") { click_button "Save" }
    expect(page).to have_css("[role=alert]")
    answer_with("recover")

    expect(page).to have_field("Title", with: "Half a thought")
  end

  it "stays on offer through a refresh of the page while someone types" do
    leave_a_draft("Half a thought")
    come_back
    fill_in "Title", with: "Something else"

    refresh_this_page
    fill_in "Notes", with: "And more"
    wait_out_draft_autosave_window
    answer_with("recover")

    expect(page).to have_field("Title", with: "Half a thought")
  end

  it "is kept from someone who types before it could be offered" do
    leave_a_draft("Half a thought")
    page.driver.browser.evaluate_on_new_document(<<~JS)
      const decrypt = crypto.subtle.decrypt.bind(crypto.subtle)
      crypto.subtle.decrypt = async (...args) => {
        await new Promise((resolve) => { window.finishDecrypting = resolve })
        return decrypt(...args)
      }
    JS
    visit "/draft_harness"
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until page.evaluate_script("typeof window.finishDecrypting === 'function'") }

    fill_in "Title", with: "Something else"
    wait_out_draft_autosave_window
    page.execute_script("window.finishDecrypting()")
    within("#harness-main") { expect(page).to have_button(I18n.t!("form_draft.recover")) }
    wait_out_draft_autosave_window
    page.execute_script("document.querySelector('#harness-main [data-action*=\"#recover\"]').click(); setTimeout(() => window.finishDecrypting(), 50)")

    expect(page).to have_field("Title", with: "Half a thought")
  end
end
