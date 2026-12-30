require "rails_helper"

# Other questions to answer while nothing is written, and a way on from a private save. See /docs/developer/screens.
RSpec.describe "Getting started on a memory, and sharing it after", :photos, type: :system, community_members: true, taking_part: true do
  def writing
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_text(form_text("stuck.heading"))
  end

  def questions = I18n.t("workspaces.memories.form.stuck.questions")
  def offered = all("[data-memory-question-target='choice']").map(&:text)

  def private_memory_page
    community = lakeside
    author = member_in(community)
    memory = private_memory(community, author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)
    memory
  end

  it "asks in the page's strongest words, and labels the title as plainly as the rows beside it" do
    writing
    look = ->(element) { element.style("color", "font-size").values }
    label = ->(key) { find("label", text: form_text(key), exact_text: true) }

    expect(look.call(label.call("words_label")).first).to eq(look.call(find("h1")).first)
    expect(look.call(label.call("title_label"))).to eq(look.call(find("[data-memory-row=who] h3")))
  end

  it "offers them right under the writing, before anything else to add" do
    writing
    top = ->(element) { element.rect["y"] }

    places = [ words_editor(form_text("words_label")), find("[aria-labelledby=memory-stuck]"), find_button(form_text("add.button")) ].map(&top)

    expect(places).to eq(places.sort)
  end

  it "asks another question when one is pressed, and puts the cursor in the writing" do
    writing
    expect(offered).to eq(questions.first(3))
    expect_aaa_in_both_themes

    click_button questions.second

    expect(words_editor(questions.second)).to have_css("[contenteditable]:focus")
    expect(page.evaluate_script("document.activeElement.getAttribute('aria-label')")).to eq(questions.second)
    expect(offered).to eq([ form_text("words_label"), questions.first, questions.third ])
  end

  it "opens with the question Memories asked, offers the usual one, and asks the same after a refused save" do
    community = lakeside
    sign_in_via_form(member_in(community))
    asked = I18n.t("workspaces.memories.prompt.questions").second

    visit new_workspace_memory_path(community, question: 1)
    expect(words_editor(asked)).to be_visible
    expect(offered).to eq([ form_text("words_label"), *questions.first(2) ])
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[role=alert]")
    expect(words_editor(asked)).to be_visible
  end

  it "steps aside once something is written, and comes back when it is all taken out" do
    writing

    write_words form_text("words_label"), with: "Oh"
    expect(page).to have_no_text(form_text("stuck.heading"))
    find(":focus").send_keys(:backspace, :backspace)

    expect(page).to have_text(form_text("stuck.heading"))
  end

  it "steps aside for a photo, and with four asks about them" do
    writing

    pick_photos jpeg_tempfile
    expect(page).to have_css("#memory-photos-heading")
    expect(page).to have_no_text(form_text("stuck.heading"))
    expect(page).to have_css("label", text: form_text("words_label"), exact_text: true)
    pick_photos jpeg_tempfile, jpeg_tempfile, jpeg_tempfile

    expect(page).to have_css("label", text: form_text("words_label_photos"), exact_text: true)
    expect(words_editor(form_text("words_label_photos"))).to have_css("[contenteditable][aria-label='#{form_text('words_label_photos')}']")
  end

  it "keeps the question already answered when photos are added after the words" do
    writing

    write_words form_text("words_label"), with: "We rowed at dawn."
    pick_photos jpeg_tempfile, jpeg_tempfile, jpeg_tempfile, jpeg_tempfile

    expect(page).to have_css("[data-memory-new-photo]", count: 4)
    expect(page).to have_css("label", text: form_text("words_label"), exact_text: true)
    expect(page).to have_no_css("label", text: form_text("words_label_photos"), exact_text: true)
  end

  it "keeps the question about the photos once it is answered, when one of them is taken off" do
    writing
    pick_photos jpeg_tempfile, jpeg_tempfile, jpeg_tempfile, jpeg_tempfile
    write_words form_text("words_label_photos"), with: "All from one weekend."

    click_button step_text("describe_photo", number: 1)
    click_button step_text("remove_one")

    expect(page).to have_text(step_text("removed_one"))
    expect(page).to have_css("label", text: form_text("words_label_photos"), exact_text: true)
  end

  it "steps aside for a link, which leaves words behind" do
    writing

    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.link")).click
    fill_in form_text("add.link_label"), with: "club.example/regatta"
    click_button form_text("add.link_add")

    expect(page).to have_css("lexxy-editor a")
    expect(page).to have_no_text(form_text("stuck.heading"))
  end

  it "keeps the answer, and stays out of the way, after a refused save" do
    writing
    click_button questions.first
    page.driver.browser.keyboard.type("Ana, who snored.")
    page.execute_script("document.querySelector('#memory_title').removeAttribute('maxlength')")
    fill_in form_text("title_label"), with: "a" * 121
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(words_editor(form_text("words_label"))).to have_css("[contenteditable]", text: "Ana, who snored.")
    expect(page).to have_no_text(form_text("stuck.heading"))
  end

  it "offers two questions on a phone" do
    with_viewport(390, 844) do
      writing

      expect(offered).to eq(questions.first(2))
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    end
  end

  it "leads from a private memory straight to who can see it, and says so no more once shared" do
    memory = private_memory_page
    expect(page).to have_css("[data-memory-audience]", text: I18n.t("workspaces.memories.side.audience_only_me"))
    expect_aaa_in_both_themes

    click_link I18n.t("workspaces.memories.side.share")

    expect(page).to have_css("#memory-audience[open]")
    expect(page).to have_css("#memory_visibility_only_me:focus")
    expect_aaa_in_both_themes
    choose form_text("visibility.community")
    click_button form_text("done")
    expect(page).to have_css("[data-save-bar] button[aria-haspopup=dialog]:focus")
    click_button form_text("audience_line.save_community")
    expect(page).to have_text(I18n.t("workspaces.memories.update.saved"))
    expect(page).to have_no_link(I18n.t("workspaces.memories.side.share"))
    expect(memory.reload.visibility).to eq("community")
  end
end
