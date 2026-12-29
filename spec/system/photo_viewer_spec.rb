require "rails_helper"

RSpec.describe "Looking at a memory's photos", :photos, type: :system, community_members: true, taking_part: true do
  def viewer_text(key, **) = I18n.t("workspaces.memories.photo_viewer.#{key}", **)

  def open_photo(number, total, description)
    click_button viewer_text("open", number: number, total: total, description: description), exact: true
  end

  def memory_with_photos(community, author, *descriptions, **attrs)
    community_memory(community, author).tap do |memory|
      descriptions.each { |description| photo_on(memory, by: author, alt_text: description, **attrs) }
    end
  end

  it "shows several as small squares, and opens one large with its caption and tags" do
    community = lakeside
    author = member_in(community)
    memory = memory_with_photos(community, author, "The pier", "The dock")
    photo_on(memory, by: author, alt_text: "The lake", body: "Flat calm").tag_with("Boathouse", by: author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)
    expect(page).to have_css("[data-photo-grid] button", count: 3)
    expect(page).to have_no_text("Flat calm")
    expect_aaa_in_both_themes

    open_photo(3, 3, "The lake")

    within("dialog[open]") do
      expect(page).to have_css("img[alt='The lake']", count: 1)
      expect(page).to have_no_css("img[alt='The pier']")
      expect(page).to have_text("Flat calm")
      expect(page).to have_link("Boathouse")
      expect(page).to have_text(viewer_text("position", number: 3, total: 3))
    end
    expect_aaa_in_both_themes
  end

  it "goes from one to the next and round again, by button and by arrow key" do
    community = lakeside
    author = member_in(community)
    memory = memory_with_photos(community, author, "The pier", "The dock")
    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)
    open_photo(1, 2, "The pier")

    click_button viewer_text("next")
    expect(page).to have_css("dialog[open] img[alt='The dock']")
    page.driver.browser.keyboard.type(:right)
    expect(page).to have_css("dialog[open] img[alt='The pier']")
    page.driver.browser.keyboard.type(:left)
    expect(page).to have_css("dialog[open] img[alt='The dock']")
    page.driver.browser.keyboard.type(:escape)

    expect(page).to have_no_css("dialog[open]")
    expect(page.evaluate_script("document.activeElement.closest('[data-photo-grid]') !== null")).to be(true)
  end

  it "opens one photo alone too, and leaves a photo with a warning of its own folded" do
    community = lakeside
    author = member_in(community)
    memory = memory_with_photos(community, author, "The pier")
    photo_on(memory, by: author, alt_text: "The storm", content_warning: "Flooding")
    sign_in_via_form(member_in(community))

    visit workspace_memory_path(community, memory)

    expect(page).to have_css("[data-photo-grid] button", count: 1)
    open_photo(1, 1, "The pier")
    expect(page).to have_css("dialog[open] figure img[alt='The pier']")
    page.driver.browser.keyboard.type(:escape)
    expect(page).to have_no_css("img[alt='The storm']")
    expect(page).to have_css("summary", text: I18n.t("workspaces.memories.content_warning_open", label: "Flooding"))
  end

  it "does the same for the photos in a reflection" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    memory.add_reflection(by: writer, body: "I was there too.")
    [ "The pier", "The dock" ].each { |description| photo_on(memory, by: writer, alt_text: description) }
    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)

    within("[data-reflection]") { open_photo(2, 2, "The dock") }

    expect(page).to have_css("[data-reflection] dialog[open] img[alt='The dock']")
  end

  it "comes back closed when the reader goes to a photo's tags and returns" do
    community = lakeside
    author = member_in(community)
    memory = memory_with_photos(community, author, "The pier", "The dock")
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)
    open_photo(2, 2, "The dock")

    within("dialog[open]") do
      click_link I18n.t("workspaces.memories.actions.tag")
      click_link I18n.t("workspaces.memories.tags.box.all")
    end
    expect(page).to have_css("[data-tag-form]")
    page.go_back

    expect(page).to have_css("[data-photo-grid]")
    expect(page).to have_no_css("dialog[open]")
  end

  it "says each photo's description with its place, as it is stepped to" do
    community = lakeside
    author = member_in(community)
    memory = memory_with_photos(community, author, "The pier", "The dock")
    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)
    open_photo(1, 2, "The pier")

    click_button viewer_text("next")

    expect(page).to have_css("dialog[open] [role=status]", text: /#{viewer_text("position", number: 2, total: 2)}\s*The dock/, visible: :all)
  end
end
