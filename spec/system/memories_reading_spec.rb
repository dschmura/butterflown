require "rails_helper"

RSpec.describe "Reading a community's memories", :photos, type: :system do
  def lakeside = create(:workspace, name: "Lakeside School", max_members: 20, primary_color: 160)

  def person_in(community, **attrs) = create(:membership, workspace: community, user: create(:user, **attrs)).user

  def written(by, body, **attrs) = MemoryResource.new(kind: "written_reflection", body: body, contributor: by, **attrs)

  it "goes from the feed to a memory, its photo, its reflections and the comments under it" do
    community = lakeside
    author = person_in(community, first_name: "Ana", last_name: "Ruiz")
    writer = person_in(community, first_name: "Ben", last_name: "Okafor")
    reader = person_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, "We rowed across the lake at dawn, before anyone else was up.") ])
    photo_on(memory, by: author, alt_text: "Two canoes pulled up on a pebble beach", body: "The north shore")
    reflection = memory.add_reflection(by: writer, body: "I remember the fog lifting off the water.")
    Comment.create!(commentable: reflection, author: reader, body: "The fog was the best part.")
    Comment.create!(commentable: memory, author: writer, body: "Thank you for writing this down.")
    sign_in_via_form(reader)

    visit workspace_memories_path(community)

    expect(page).to have_css("h1", text: "Lakeside School")
    card = find("[data-memory-card='#{memory.id}']")
    expect(card).to have_text("Ana Ruiz")
    expect(card).to have_text("1 reflection")
    expect(card).to have_css("img[alt='Two canoes pulled up on a pebble beach']")

    card.click_link(I18n.t("workspaces.memories.read"))

    expect(page).to have_css("h1", text: I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
    expect(page).to have_css("figure img[alt='Two canoes pulled up on a pebble beach']")
    expect(page).to have_css("figcaption", text: "The north shore")
    within("[data-reflection='#{reflection.id}']") do
      expect(page).to have_text("Ben Okafor")
      expect(page).to have_text("The fog was the best part.")
    end
    within("[data-memory-comments]") { expect(page).to have_text("Thank you for writing this down.") }
    expect(page.evaluate_script("document.querySelector('figure img').naturalWidth")).to be > 0
  end

  it "keeps a content warning folded until the reader chooses to open it" do
    community = lakeside
    author = person_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, "What happened in the dorm that spring.", content_warning: "Abuse") ])
    sign_in_via_form(person_in(community))

    visit workspace_memories_path(community)

    expect(page).to have_text(I18n.t("workspaces.memories.content_warning", label: "Abuse"))
    expect(page).to have_no_text("What happened in the dorm that spring.")

    visit workspace_memory_path(community, memory)

    expect(page).to have_no_text("What happened in the dorm that spring.")
    find("summary", text: I18n.t("workspaces.memories.content_warning_open", label: "Abuse")).click
    expect(page).to have_text("What happened in the dorm that spring.")
  end

  it "reads on a phone, with nothing wider than the screen" do
    community = lakeside
    author = person_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, "A long memory. " * 40) ])
    photo_on(memory, by: author)
    sign_in_via_form(person_in(community))
    cdp_resize(375, 812)

    visit workspace_memory_path(community, memory)

    expect(page).to have_css("h1")
    expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
  end

  it "tells a new community there is nothing yet" do
    community = lakeside
    sign_in_via_form(person_in(community))

    visit workspace_memories_path(community)

    expect(page).to have_text(I18n.t("workspaces.memories.index.empty"))
  end
end
