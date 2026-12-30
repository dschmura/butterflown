require "rails_helper"

RSpec.describe "Reading a community's memories", :photos, type: :system, community_members: true do
  def written(by, body, **attrs) = MemoryResource.new(kind: "written_reflection", body: body, contributor: by, **attrs)

  it "goes from the feed to a memory, its photo, its reflections and the comments under it" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    writer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
    reader = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, "We rowed across the lake at dawn, before anyone else was up.") ])
    photo_on(memory, by: author, alt_text: "Two canoes pulled up on a pebble beach", body: "The north shore")
    reflection = memory.add_reflection(by: writer, body: "I remember the fog lifting off the water.")
    Comment.create!(commentable: reflection, author: reader, body: "The fog was the best part.")
    Comment.create!(commentable: memory, author: writer, body: "Thank you for writing this down.")
    sign_in_via_form(reader)

    visit workspace_path(community)

    expect(page).to have_css("h1", text: "Lakeside School")
    card = find("[data-memory-card='#{memory.id}']")
    expect(card).to have_text("Ana Ruiz")
    expect(card).to have_text(I18n.t("workspaces.memories.counts.reflections", count: 1))
    expect_aaa_in_both_themes
    expect(card).to have_css("img[alt='Two canoes pulled up on a pebble beach']")

    photo = card.find("img[alt='Two canoes pulled up on a pebble beach']")
    x, y, width, height = photo.rect.values_at("x", "y", "width", "height")
    page.driver.browser.mouse.click(x: x + (width / 2), y: y + (height / 2))

    expect(page).to have_css("h1", text: I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
    expect(page).to have_css("[data-photo-grid] img[alt='Two canoes pulled up on a pebble beach']")
    expect(page).to have_css("[data-photo-grid]", text: "The north shore")
    within("[data-reflection='#{reflection.id}']") do
      expect(page).to have_text("Ben Okafor")
      expect(page).to have_text("The fog was the best part.")
    end
    within("[data-memory-comments]") { expect(page).to have_text("Thank you for writing this down.") }
    # The photo controller answered with an image the browser could decode, not just a tag with a src.
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "photo not decoded" unless page.evaluate_script("document.querySelector('[data-photo-grid] button img').naturalWidth").to_i.positive?
    end
    expect_aaa_in_both_themes
  end

  it "keeps a content warning folded until the reader chooses to open it" do
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, "What happened in the dorm that spring.", content_warning: "Abuse") ])
    sign_in_via_form(member_in(community))

    visit workspace_path(community)

    expect(page).to have_text(I18n.t("workspaces.memories.content_warning", label: "Abuse"))
    expect(page).to have_no_text("What happened in the dorm that spring.")

    visit workspace_memory_path(community, memory)

    expect(page).to have_no_text("What happened in the dorm that spring.")
    find("summary", text: I18n.t("workspaces.memories.content_warning_open", label: "Abuse")).click
    expect(page).to have_text("What happened in the dorm that spring.")
  end

  it "sets a story, lists and all, in the size it is written in, a little smaller on a phone" do
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, nil, words: "<p>We rowed at dawn.</p><ul><li>Two canoes</li></ul><p>Then breakfast.</p>") ])
    sign_in_via_form(author)
    size_of = ->(selector) { page.evaluate_script("(({ fontSize, lineHeight }) => [ fontSize, (parseFloat(lineHeight) / parseFloat(fontSize)).toFixed(1) ])(getComputedStyle(document.querySelector(#{selector.to_json})))") }

    visit workspace_memory_path(community, memory)
    expect(page).to have_css("[data-memory-words] p", text: "Then breakfast.")
    expect(size_of.("[data-memory-words] p")).to eq([ "19px", "1.7" ])
    expect(size_of.("[data-memory-words] li")).to eq([ "19px", "1.7" ])
    page.execute_script("document.querySelector('[data-memory-words]').insertAdjacentHTML('beforeend', '<figure class=attachment><div class=attachment__facts><p class=text-sm>Sound, 3:05</p></div></figure>')")
    expect(size_of.("[data-memory-words] .attachment__facts p").first).to eq("14px")
    with_viewport(390, 844) { expect(size_of.("[data-memory-words] p")).to eq([ "18px", "1.7" ]) }

    visit edit_workspace_memory_path(community, memory)
    expect(page).to have_css("[contenteditable] p", text: "Then breakfast.")
    expect(size_of.("[contenteditable] p")).to eq([ "19px", "1.7" ])
    expect(size_of.("[contenteditable] li")).to eq([ "19px", "1.7" ])
  end

  it "reads on a phone, with nothing wider than the screen" do
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ written(author, "A long memory. " * 40) ])
    photo_on(memory, by: author)
    sign_in_via_form(member_in(community))
    cdp_resize(375, 812)

    visit workspace_memory_path(community, memory)

    expect(page).to have_css("h1")
    expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
  end
end
