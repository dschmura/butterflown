require "rails_helper"

# A file in a memory's words, still being prepared when the page opens: the page shows it once it is ready, and keeps
# what the reader was doing meanwhile. See /docs/developer/memories.
RSpec.describe "A memory's file being prepared", :photos, type: :system, community_members: true, taking_part: true, word_files: true do
  # The test adapter only records broadcasts, so these examples deliver them as production does.
  around do |example|
    ActionCable.server.config.cable = { "adapter" => "async" }
    ActionCable.server.restart
    example.run
  ensure
    ActionCable.server.config.cable = { "adapter" => "test" }
    ActionCable.server.restart
  end

  def reading_while_it_prepares(words_of: :memory)
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    file = uploaded_into(community, by: ana)
    if words_of == :comment
      memory = community_memory(community, ana)
      Comment.create!(commentable: memory, author: ana, words: words_with(file))
    else
      memory = memory_with_words(community, ana, words_with(file))
    end
    sign_in_via_cookie(person_in(community, "Ben", "Okafor"))
    visit workspace_memory_path(community, memory)
    expect(page).to have_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
    page.execute_script("window.notReloaded = true")
    file
  end

  def comment_label = I18n.t("workspaces.memories.comments.form.label")

  it "draws the file in place, in a memory, and stops listening" do
    file = reading_while_it_prepares
    streams = page.all("turbo-cable-stream-source", visible: :all).size

    finish_preparing(file)

    expect(page).to have_css("[data-memory-words] figure img")
    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_css("turbo-cable-stream-source", visible: :all, count: streams - 1)
    expect(page.evaluate_script("window.notReloaded")).to be(true)
    expect_aaa_in_both_themes
  end

  it "draws the file in place in a comment" do
    file = reading_while_it_prepares(words_of: :comment)

    finish_preparing(file)

    expect(page).to have_css("[data-comment-words] figure img")
  end

  it "keeps a half-written comment, which can still be posted, and then empties the box" do
    file = reading_while_it_prepares
    write_comment comment_label, with: "I remember that"

    finish_preparing(file)

    expect(page).to have_css("[data-memory-words] figure img")
    expect(words_editor(comment_label)).to have_css("[contenteditable]", text: "I remember that")
    page.driver.browser.keyboard.type(" day")
    click_button I18n.t("workspaces.memories.comments.form.post")
    expect(page).to have_css("[data-comment-words]", text: "I remember that day")
    find("summary", text: comment_label, exact_text: true).click
    expect(words_editor(comment_label)).to have_no_css("[contenteditable]", text: "I remember that day")
  end

  it "keeps a half-written comment begun after another was posted" do
    file = reading_while_it_prepares
    write_comment comment_label, with: "First."
    click_button I18n.t("workspaces.memories.comments.form.post")
    expect(page).to have_css("[data-comment-words]", text: "First.")
    write_comment comment_label, with: "Second thought"

    finish_preparing(file)

    expect(page).to have_css("[data-memory-words] figure img")
    expect(words_editor(comment_label)).to have_css("[contenteditable]", text: "Second thought")
  end

  it "keeps an opened content warning open" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    file = uploaded_into(community, by: ana)
    memory = memory_with_words(community, ana, words_with(file))
    memory.resources.first.update!(content_warning: "Grief")
    sign_in_via_cookie(ana)
    visit workspace_memory_path(community, memory)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
    find("[data-content-warning] summary").click

    finish_preparing(file)

    expect(page).to have_css("[data-content-warning][open] figure img")
  end
end
