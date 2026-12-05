require "rails_helper"

# A memory's words in the browser: a short toolbar of words worked from the keyboard, nothing to upload, and a draft
# kept only in the tab, with no photo in it, until the memory is saved or the member signs out.
RSpec.describe "Writing a memory's words", :photos, type: :system, community_members: true, taking_part: true do
  def editor_text(key) = I18n.t("workspaces.memories.editor.#{key}")

  def focused = page.evaluate_script("document.activeElement.textContent.trim()")

  def press(*keys) = find(":focus").send_keys(keys)

  def stored(kind) = page.evaluate_script("Object.keys(#{kind}Storage).filter(k => k.startsWith('draft:v1:'))")

  def wait_for_session_draft(draft_key:) = wait_for_draft(draft_key, store: "session")

  def sign_out
    find("#user-menu-button, [aria-controls='user-menu']", match: :first).click
    click_button I18n.t("navigation.sign_out"), match: :first
    expect(page).to have_current_path(new_session_path, ignore_query: true)
  end

  def style(selector, property) = page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).#{property}")

  def toolbar_button(name) = find("lexxy-toolbar button[name='#{name}']")

  def form_draft_fields
    page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1]
      import("controllers/form_draft_controller").then((m) => done(Object.keys(m.serializeForm(document.getElementById("memory-draft-form")))))
    JS
  end

  it "formats with a toolbar of words, reached and worked from the keyboard, and keeps the formats" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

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
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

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
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    attach_file I18n.t("workspaces.memories.form.add_photo"), jpeg_tempfile
    fill_in I18n.t("workspaces.memories.form.alt_label"), with: "Two canoes on a pebble beach"
    write_words label, with: "The island before breakfast."
    wait_for_session_draft(draft_key:)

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
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    sign_out

    expect(stored("session")).to be_empty
  end

  it "says how to reach the formatting, labels the link's address, and marks focus and pressed without colour" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    editor = words_editor(label)
    hint = find("##{editor[:id]}-keys")
    expect(hint).to have_text(editor_text("keys_hint"))
    expect(editor["aria-describedby"].split).to include(hint[:id])
    expect(page).to have_css("[contenteditable][aria-describedby~='#{hint[:id]}']")
    write_words label, with: "We rowed"
    press(:shift, :tab)
    expect(style(":focus", "outlineStyle")).to eq("solid")
    expect(style(":focus", "outlineWidth")).to eq("2px")
    resting = style("lexxy-toolbar button[name='bold']", "fontWeight")
    press(:enter)
    unpressed_fill = style("lexxy-toolbar button[name='italic']", "backgroundColor")
    expect(resting).to eq("400")
    expect(page).to have_css("lexxy-toolbar button[name='bold'][aria-pressed='true']", style: { "font-weight" => "700" })
    expect(find("lexxy-toolbar button[name='bold']").style("background-color")["background-color"]).not_to eq(unpressed_fill)
    toolbar_button("link").click
    url = find_field(editor_text("link_url"))
    expect(page).to have_css("label[for='#{url[:id]}']", text: editor_text("link_url"), visible: :visible)
    expect(url[:placeholder]).to be_blank
    expect(url["aria-describedby"]).to eq("#{url[:id].delete_suffix('-url')}-hint")
  end

  it "presses and lets go of every format, and opens and closes the link dialog" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "We rowed"

    %w[bold italic quote unordered-list ordered-list].each do |name|
      toolbar_button(name).click
      expect(page).to have_css("lexxy-toolbar button[name='#{name}'][aria-pressed='true']"), name
      toolbar_button(name).click
      expect(page).to have_css("lexxy-toolbar button[name='#{name}'][aria-pressed='false']"), name
    end
    expect(toolbar_button("link")["aria-expanded"]).to eq("false")
    toolbar_button("link").click
    expect(page).to have_css("lexxy-toolbar button[name='link'][aria-expanded='true']")
    find(":focus").send_keys(:escape)
    expect(page).to have_css("lexxy-toolbar button[name='link'][aria-expanded='false']")
  end

  it "offers a draft with a visible notice and buttons, and scrubs both keys from the page" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)
    visit new_workspace_memory_path(community)

    notice = find("[data-form-draft-target='notice']")
    expect(notice).to have_text(I18n.t("form_draft.notice"))
    expect(notice).to have_button(I18n.t("form_draft.recover"))
    expect(page.evaluate_script("document.querySelectorAll('meta[name^=\"form-draft\"][name$=\"-key\"]').length")).to eq(0)
  end

  it "lets a draft go after 48 hours" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    cdp_add_init_script("const realNow = Date.now.bind(Date); Date.now = () => realNow() + 49 * 60 * 60 * 1000")
    visit new_workspace_memory_path(community)
    wait_for_storage("!Object.keys(sessionStorage).some(k => k.startsWith('draft:v1:'))")

    expect(page).to have_no_text(I18n.t("form_draft.notice"))
  end

  it "keeps a draft to its tab: a new tab finds none" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    within_window(open_new_window) do
      visit new_workspace_memory_path(community)
      expect(words_editor(label)).to have_css("[contenteditable]")
      expect(page).to have_no_text(I18n.t("form_draft.notice"))
      expect(stored("session")).to be_empty
    end
  end

  it "clears a tab's draft once another tab signs out, and a new sign-in never reads it" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)
    other_tab = open_new_window

    within_window(other_tab) do
      visit workspace_path(community)
      sign_out
      sign_in_via_form(author)
    end
    visit new_workspace_memory_path(community)

    expect(words_editor(label)).to have_css("[contenteditable]")
    expect(page).to have_no_text(I18n.t("form_draft.notice"))
    expect(stored("session")).to be_empty
  end

  it "clears a tab's draft on its next page once another tab signed out, though no draft form loads" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")
    draft_key = "workspace_#{community.id}:new_memory"

    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words label, with: "Half a thought."
    wait_for_session_draft(draft_key:)

    within_window(open_new_window) do
      visit workspace_path(community)
      sign_out
    end
    visit new_workspace_memory_path(community)

    expect(page).to have_current_path(new_session_path, ignore_query: true)
    expect(stored("session")).to be_empty
  end

  it "still saves the words when the browser blocks tab storage" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    label = I18n.t("workspaces.memories.form.words_label")

    sign_in_via_form(author)
    cdp_add_init_script(<<~JS)
      Object.defineProperty(window, "sessionStorage", { get() { throw new DOMException("blocked", "SecurityError") } })
    JS
    visit new_workspace_memory_path(community)
    write_words label, with: "Kept anyway."
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(page).to have_css("[data-memory-words]", text: "Kept anyway.")
  end
end
