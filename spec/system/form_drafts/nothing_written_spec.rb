# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Form drafts of a form with nothing written", type: :system do
  def open_harness
    create(:user).tap do |user|
      sign_in_via_cookie(user)
      visit "/draft_harness"
    end
  end

  def draft_of(user, form = "harness-story")
    page.evaluate_script("localStorage.getItem(arguments[0])", draft_storage_key(user, form))
  end

  def wait_until_no_draft(user)
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 while draft_of(user) }
  end

  def come_back
    visit "/draft_harness"
    expect(page).to have_css("#harness-story lexxy-editor [contenteditable='true']")
  end

  it "keeps no draft when only a choice was made" do
    user = open_harness

    select "friends", from: "Audience"
    wait_out_draft_autosave_window

    expect(draft_of(user)).to be_nil
  end

  it "drops the draft when everything written is deleted again" do
    user = open_harness
    fill_in "Words", with: "Oh"
    wait_for_draft("harness-story")

    fill_in "Words", with: ""

    wait_until_no_draft(user)
  end

  it "keeps the words of a draft on offer when someone makes a choice first" do
    open_harness
    fill_in "Words", with: "Half a thought"
    wait_for_draft("harness-story")
    come_back
    expect(page).to have_button(I18n.t!("form_draft.recover"))

    select "friends", from: "Audience"
    wait_out_draft_autosave_window
    click_button I18n.t!("form_draft.recover")

    expect(page).to have_field("Words", with: "Half a thought")
  end

  it "does not offer an empty draft that is already stored" do
    user = open_harness
    unmark = 'document.querySelectorAll("[data-form-draft-content]").forEach((el) => el.removeAttribute("data-form-draft-content"))'
    page.execute_script(unmark)
    select "friends", from: "Audience"
    wait_for_draft("harness-story")

    come_back
    wait_out_draft_autosave_window

    expect(draft_of(user)).to be_present
    expect(page).to have_no_button(I18n.t!("form_draft.recover"))
  end

  it "counts an address in angle brackets as written, though it looks like a tag" do
    open_harness

    fill_in "Words", with: "<dana@example.com>"

    wait_for_draft("harness-story")
  end

  it "counts a picture in the editor as written" do
    open_harness
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "canoe.png", content_type: "image/png")
    url = Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true)
    picture = ActionText::Attachment.from_attachable(blob, url: url).to_html
    come_back

    page.execute_script("document.querySelector('#harness-story lexxy-editor').value = arguments[0]", picture)

    expect(page).to have_css("#harness-story lexxy-editor figure img")
    wait_for_draft("harness-story")
  end
end
