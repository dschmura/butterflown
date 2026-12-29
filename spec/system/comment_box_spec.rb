require "rails_helper"

RSpec.describe "The box a comment is written in", type: :system, community_members: true, taking_part: true do
  def box_label = I18n.t("workspaces.memories.comments.form.label")

  def box = find("[data-memory-comments] summary", text: box_label, exact_text: true)

  def reading_a_memory
    community = lakeside
    community_memory(community, member_in(community)).tap do |memory|
      sign_in_via_form(member_in(community))
      visit workspace_memory_path(community, memory)
    end
  end

  it "is one line until it is pressed, then an editor ready to type in, and one line again once posted" do
    memory = reading_a_memory
    expect(page).to have_no_css("[data-memory-comments] lexxy-editor")
    expect_aaa_in_both_themes

    box.click
    expect(page).to have_css("#comment-on-memory-body:focus-within")
    page.driver.browser.keyboard.type("I was there too.")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.comments.form.post")

    expect(page).to have_css("[data-comment-words]", text: "I was there too.")
    expect(page).to have_no_css("[data-memory-comments] lexxy-editor")
    expect(memory.comments.count).to eq(1)
  end

  it "opens from the keyboard, and from Comment under the story" do
    reading_a_memory
    box.send_keys(:enter)
    expect(page).to have_css("#comment-on-memory-body:focus-within")
    page.refresh

    click_link I18n.t("workspaces.memories.actions.comment")

    expect(page).to have_css("#comment-on-memory-body:focus-within")
  end

  it "closes again without posting, and keeps what was written" do
    memory = reading_a_memory
    box.click
    expect(page).to have_css("#comment-on-memory-body:focus-within")
    page.driver.browser.keyboard.type("Half a thought")

    click_button I18n.t("workspaces.memories.comments.form.close")

    expect(page).to have_no_css("[data-memory-comments] lexxy-editor")
    expect(page.evaluate_script("document.activeElement.localName")).to eq("summary")
    box.click
    expect(page).to have_css("#comment-on-memory-body", text: "Half a thought")
    expect(memory.comments).to be_empty
  end

  it "leaves the keyboard on a comment just posted or changed, and near where one was taken down" do
    memory = reading_a_memory
    box.click
    expect(page).to have_css("#comment-on-memory-body:focus-within")
    page.driver.browser.keyboard.type("I was there too.")
    click_button I18n.t("workspaces.memories.comments.form.post")
    expect(page).to have_css("li[data-comment]:focus", text: "I was there too.")
    expect_aaa_in_both_themes

    edit = edit_workspace_memory_comment_path(memory.workspace, memory, memory.comments.sole)
    visit edit
    click_button I18n.t("workspaces.memories.comments.edit.save")
    expect(page).to have_css("li[data-comment]:focus", text: "I was there too.")
    visit edit
    click_button I18n.t("workspaces.memories.comments.edit.delete")
    expect(page).to have_css("#comments-heading:focus")
  end
end
