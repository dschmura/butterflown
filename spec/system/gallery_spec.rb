require "rails_helper"

RSpec.describe "A community's gallery", :photos, type: :system, word_files: true, community_members: true, taking_part: true do
  it "goes from the community's page to its photos, and from a photo to its memory" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory = carnival(community, author)
    photo_on(memory, by: author, alt_text: "Skaters on the pond")
    memory_with(*(1..7).map { "Boat #{it}" }, community: community, author: author)
    sound = create(:stored_file, uploader: author, workspace: community, kind: "audio", details: { "duration" => 65 }, description: "The bus singalong")
    memory_with_words(community, author, words_with(sound))
    sound.reload.update_columns(state: "ready")
    sign_in_via_form(member_in(community))
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.gallery")

    expect(page).to have_css("h1", text: I18n.t("workspaces.galleries.show.heading"))
    expect(page).to have_link("Boat 6")
    expect(page).to have_no_link("Boat 7")
    expect(page).to have_link("Sound, 1:05 The bus singalong")
    expect_aaa_in_both_themes

    open_filter = ->(name) { find("[data-gallery-filters] summary", text: name, exact_text: true).click }
    open_filter.call("Person")
    choose "Ana Ruiz", allow_label_click: true
    expect_aaa_in_both_themes
    open_filter.call("Years")
    expect(page).to have_no_field("Ana Ruiz", type: "radio")
    select "1987", from: I18n.t("workspaces.galleries.filters.from")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.galleries.filters.submit")

    expect(page).to have_css("[data-gallery-chosen]", text: "Ana Ruiz")
    expect(page).to have_css("[data-gallery-chosen]", text: "from 1987 on")
    expect_aaa_in_both_themes
    click_link "Skaters on the pond"

    expect(page).to have_css("h1", text: "Winter Carnival")
  end

  it "stays open when a name is pressed, or the space beside one" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory_with("The dock", community: community, author: author)
    sign_in_via_form(member_in(community))
    visit workspace_gallery_path(community)
    find("[data-gallery-filters] summary", text: "Person", exact_text: true).click
    open = "[data-gallery-filters] details[open]"

    find("#{open} label", text: "Ana Ruiz").find("span", text: "Ana Ruiz").click

    expect(page).to have_checked_field("Ana Ruiz", type: "radio")
    find("#{open} > div").click(x: 4, y: 4)
    expect(page).to have_css(open)
  end

  it "keeps each filter's choices on a phone's screen, and closes them on Escape" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory_with("The dock", community: community, author: author).tap { it.update!(happened: "1987") }.tag_with("Regatta", by: author)
    sign_in_via_form(member_in(community))
    cdp_resize(320, 640)
    visit workspace_gallery_path(community)
    dismiss_cookie_banner

    %w[Person Years Tags].each do |name|
      find("[data-gallery-filters] summary", text: name, exact_text: true).click
      expect(page).to have_css("[data-gallery-filters] details[open]", count: 1)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      left, right = page.evaluate_script("(({ left, right }) => [left, right])(document.querySelector('[data-gallery-filters] details[open] > div').getBoundingClientRect())")
      expect(left).to be >= 0
      expect(right).to be <= 320
    end

    send_keys :escape
    expect(page).to have_no_css("[data-gallery-filters] details[open]")
    expect(page.evaluate_script("document.activeElement.textContent.trim()")).to eq("Tags")

    send_keys :enter
    expect(page).to have_css("[data-gallery-filters] details[open]")
    send_keys %i[shift tab]
    expect(page).to have_no_css("[data-gallery-filters] details[open]")
  end
end
