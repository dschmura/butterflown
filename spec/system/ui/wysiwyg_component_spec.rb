# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Wysiwyg component", type: :system do
  def editor_value = page.evaluate_script("document.querySelector('lexxy-editor').value")

  # This app loads Lexxy, so the page is given Trix as Action Text ships it.
  def open_with_trix(scenario)
    visit "/rails/view_components/ui/wysiwyg_component/#{scenario}"
    page.execute_script(File.read(Rails.application.assets.load_path.find("trix.js").path))
    find("trix-editor[contenteditable]")
  end

  it "with Lexxy has a name, takes text and refuses files" do
    visit "/rails/view_components/ui/wysiwyg_component/lexxy"

    editor = find("lexxy-editor [contenteditable='true']", text: "Edit this rich text")
    expect(editor["aria-label"]).to eq(I18n.t("modelrails_ui.wysiwyg.label"))
    expect(page.evaluate_script("document.querySelector('lexxy-editor').supportsAttachments")).to be(false)

    editor.click
    page.driver.browser.keyboard.type("Hi ")

    expect(page).to have_css("lexxy-editor", text: "Hi")
    expect(editor_value).to include("Hi", "<strong>rich text</strong>")
  end

  it "with Lexxy is drawn in its own styles, and passes AAA in both themes" do
    visit "/rails/view_components/ui/wysiwyg_component/lexxy"

    expect(page).to have_css("lexxy-toolbar button[name='bold']")
    expect(page.evaluate_script("getComputedStyle(document.querySelector('lexxy-toolbar')).display")).to eq("flex")
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "with Trix makes text bold from its toolbar, and passes AAA in both themes" do
    open_with_trix("default").click
    click_button I18n.t("modelrails_ui.wysiwyg.bold")
    page.driver.browser.keyboard.type("Our tour")

    expect(page).to have_css("trix-editor strong", text: "Our tour")
    expect(page).to have_css("trix-toolbar button[aria-pressed='true']", count: 1)
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "with Trix asks for a link's address, says when it is wrong, and passes AAA in both themes" do
    open_with_trix("default").click
    click_button I18n.t("modelrails_ui.wysiwyg.link")
    fill_in I18n.t("modelrails_ui.wysiwyg.address"), with: "tour"
    click_button I18n.t("modelrails_ui.wysiwyg.add_link")

    expect(page).to have_css("[role='alert']", text: I18n.t("modelrails_ui.wysiwyg.address_error"))
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "with Trix shows lists and links as such, and passes AAA in both themes with the link box open" do
    open_with_trix("default")
    page.execute_script(<<~JS)
      const editor = document.querySelector("trix-editor")
      editor.focus()
      editor.editor.loadHTML("<div>Our <a href='https://example.com'>tour</a></div><ul><li>One</li></ul><ol><li>Two</li></ol>")
      editor.editor.setSelectedRange([4, 8])
    JS
    click_button I18n.t("modelrails_ui.wysiwyg.link")

    expect(page).to have_css("trix-editor a span", text: "tour")
    expect(find("trix-editor a").style("text-decoration-line")).to eq("text-decoration-line" => "underline")
    expect(find("trix-editor ul").style("list-style-type")).to eq("list-style-type" => "disc")
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "with Trix starts with the text it is given, and can go without its toolbar" do
    expect(open_with_trix("with_value")).to have_css("strong", text: "rich text")
    expect_aaa_in_both_themes(include: [ "body" ])

    open_with_trix("without_toolbar")
    expect(page).to have_no_button
    expect_aaa_in_both_themes(include: [ "body" ])
  end
end
