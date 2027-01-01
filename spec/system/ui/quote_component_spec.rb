# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Quote component", type: :system do
  def select_part_of_the_passage
    page.execute_script(<<~JS)
      const text = document.querySelector("[data-quote-target=passage] p").firstChild
      getSelection().setBaseAndExtent(text, 4, text, 13)
    JS
  end

  def quote_button = I18n.t("modelrails_ui.quote.button_label", author: "Ana")

  def quote_intro = I18n.t("modelrails_ui.quote.intro", author: "Ana")

  def open_the_editor
    visit "/rails/view_components/ui/quote_component/in_an_editor"
    find("lexxy-editor [contenteditable='true']")
  end

  def lexxy_html = page.evaluate_script("document.querySelector('lexxy-editor').value")

  it "puts the whole passage in the field, below what is already there" do
    visit "/rails/view_components/ui/quote_component/default"
    fill_in "Comment", with: "Thanks!"

    click_button quote_button

    expect(page).to have_field("Comment", with: /\AThanks!\n\n#{quote_intro}\n\n> The first day was long\..*\n>\n> The second was short/, focused: true)
  end

  it "quotes the selected part from the button beside it, and passes AAA in both themes with it" do
    visit "/rails/view_components/ui/quote_component/default"
    select_part_of_the_passage

    expect(page).to have_css("[data-quote-target=shortcut]")
    expect_aaa_in_both_themes(include: [ "body" ])
    find("[data-quote-target=shortcut]").click

    expect(page).to have_field("Comment", with: "#{quote_intro}\n\n> first day\n\n")
    expect(page).to have_no_css("[data-quote-target=shortcut]")
  end

  it "names each button after its author when passages share a field, and passes AAA in both themes" do
    visit "/rails/view_components/ui/quote_component/several_passages"

    click_button quote_button
    click_button I18n.t("modelrails_ui.quote.button_label", author: "Kim")

    expect(page).to have_field("Reply", with: /We left at six.*It rained on the second day/m)
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "adds a quote block below the text in Lexxy, and passes AAA in both themes" do
    open_the_editor.click
    page.driver.browser.keyboard.type("Thanks!")
    expect(page).to have_css("lexxy-editor p", text: "Thanks!")

    click_button quote_button

    expect(page).to have_css("lexxy-editor blockquote", text: "We left at six and walked until dark.")
    page.driver.browser.keyboard.type("Me too")
    expect(page).to have_css("lexxy-editor p", text: "Me too")
    expect(lexxy_html).to match(/Thanks!.*<blockquote>.*Me too/m)
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "adds nothing in Lexxy while a file is still uploading, so the file is kept" do
    open_the_editor
    start_an_upload_that_never_ends

    click_button quote_button

    expect(page.evaluate_script("document.querySelector('lexxy-editor').validationMessage")).to be_present
    expect(page).to have_css("lexxy-editor figure")
    expect(page).to have_no_css("lexxy-editor blockquote")
  end

  # The example's editor takes no files, so this swaps in one that does.
  def start_an_upload_that_never_ends
    page.execute_script(<<~JS)
      Object.assign(XMLHttpRequest.prototype, { send() {} })
      const old = document.querySelector("lexxy-editor")
      const editor = document.createElement("lexxy-editor")
      for (const { name, value } of old.attributes) if (!["attachments", "connected"].includes(name)) editor.setAttribute(name, value)
      editor.dataset.directUploadUrl = "/rails/active_storage/direct_uploads"
      editor.dataset.blobUrlTemplate = "/x/:signed_id/:filename"
      old.replaceWith(editor)
    JS
    find("lexxy-editor [contenteditable='true']")
    page.execute_script(<<~JS, Base64.strict_encode64(file_fixture("stored_files/details.jpg").binread))
      const bytes = Uint8Array.from(atob(arguments[0]), (c) => c.charCodeAt(0))
      document.querySelector("lexxy-editor").contents.uploadFiles([ new File([ bytes ], "details.jpg", { type: "image/jpeg" }) ], { selectLast: true })
    JS
    expect(page).to have_css("lexxy-editor figure")
  end
end
