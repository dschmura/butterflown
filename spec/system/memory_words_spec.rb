require "rails_helper"

# A memory's words in the browser: a short toolbar of words worked from the keyboard, nothing to upload, and a draft
# kept only in the tab, with no photo in it, until the memory is saved or the member signs out.
RSpec.describe "Writing a memory's words", :photos, type: :system, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:author) { member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz")) }
  let(:label) { I18n.t("workspaces.memories.form.words_label") }
  let(:draft_key) { "workspace_#{community.id}:new_memory" }

  def editor_text(key) = I18n.t("workspaces.memories.editor.#{key}")

  def focused = page.evaluate_script("document.activeElement.textContent.trim()")

  def press(*keys) = find(":focus").send_keys(keys)

  def stored(kind) = page.evaluate_script("Object.keys(#{kind}Storage).filter(k => k.startsWith('draft:v1:'))")

  def wait_for_session_draft
    Timeout.timeout(Capybara.default_max_wait_time) do
      sleep 0.05 until stored("session").any? { |key| key.end_with?(draft_key) }
    end
  end

  def form_draft_fields
    page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1]
      import("controllers/form_draft_controller").then((m) => done(Object.keys(m.serializeForm(document.getElementById("memory-draft-form")))))
    JS
  end

  it "formats with a toolbar of words, reached and worked from the keyboard, and keeps the formats" do
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    toolbar = find("lexxy-toolbar[role='toolbar'][aria-label='#{editor_text('toolbar')}']")
    expect(toolbar.all("button[name]", visible: :all).map { |button| button.text.strip })
      .to eq(%w[bold italic link quote bullets numbers].map { |key| editor_text(key) })
    expect(page).to have_no_css("lexxy-editor input[type=file], lexxy-editor [data-command^='upload']", visible: :all)
    write_words label, with: "We rowed "
    press(:shift, :tab)
    expect(focused).to eq(editor_text("bold"))
    press(:right)
    expect(focused).to eq(editor_text("italic"))
    press(:left)
    press(:enter)
    expect(page).to have_css("lexxy-toolbar button[name='bold'][aria-pressed='true']")
    press(:tab)
    expect(page.evaluate_script("document.activeElement.isContentEditable")).to be(true)
    page.driver.browser.keyboard.type("boldly")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(page).to have_css("[data-memory-words] strong", text: "boldly")
  end

  it "adds a link from the keyboard, through a labelled dialog, that opens without a referrer" do
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "The club"
    3.times { press(:shift, :left) }

    press(:shift, :tab)
    press(:right)
    press(:right)
    expect(focused).to eq(editor_text("link"))
    press(:enter)
    dialog = find("[data-dropdown-panel][role='dialog'][aria-label='#{editor_text('link')}']")
    expect(page.evaluate_script("document.activeElement.id")).to eq(dialog.find("input")[:id])
    expect_aaa_in_both_themes
    page.driver.browser.keyboard.type("https://club.example/")
    press(:enter)
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_css("[data-memory-words] a[href='https://club.example/'][rel='nofollow noopener noreferrer ugc']")
  end

  it "keeps a draft of the words in this tab only, never a photo, and lets it go on save" do
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    attach_file I18n.t("workspaces.memories.form.add_photo"), jpeg_tempfile
    fill_in I18n.t("workspaces.memories.form.alt_label"), with: "Two canoes on a pebble beach"
    write_words label, with: "The island before breakfast."
    wait_for_session_draft

    expect(stored("local")).to be_empty
    expect(form_draft_fields.grep(/own_resources_attributes\]\[(?!0\])/)).to be_empty
    expect(form_draft_fields).to include("memory[own_resources_attributes][0][words]")
    visit new_workspace_memory_path(community)
    click_button I18n.t("form_draft.recover")
    expect(words_editor(label)).to have_css("[contenteditable]", text: "The island before breakfast.")
    expect(page).to have_field(I18n.t("workspaces.memories.form.alt_label"), with: "")
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(stored("session")).to be_empty
  end

  it "lets the tab's drafts go when the member signs out" do
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft

    find("#user-menu-button, [aria-controls='user-menu']", match: :first).click
    click_button I18n.t("navigation.sign_out"), match: :first

    expect(page).to have_current_path(new_session_path, ignore_query: true)
    expect(stored("session")).to be_empty
  end
end
