require "rails_helper"

RSpec.describe "The menu on each photo of a memory's form", :photos, type: :system, community_members: true, taking_part: true do
  def files(*names)
    folder = Dir.mktmpdir
    names.map { |name| File.join(folder, name).tap { |path| File.binwrite(path, jpeg_with_location) } }
  end

  def order_on_the_page = all("[data-photo-grid] button img").map { |image| image["alt"] }

  it "chooses a cover and an order, which the memory's page then shows" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    from_the_menu_of(3, "move_earlier")
    expect(page).to have_css("[role=status]", text: step_text("moved", number: 2, total: 3), visible: :all)
    from_the_menu_of(1, "move_later")
    expect(photos_on_the_form).to eq([ "The lake", "The pier", "The dock" ])
    from_the_menu_of(3, "use_cover")
    expect(page).to have_css("[data-photo-cover-mark]", text: step_text("cover"), count: 1)
    expect_aaa_in_both_themes
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("[data-memory-cover] img[alt='The dock']")
    expect(order_on_the_page).to eq([ "The dock", "The lake", "The pier" ])
  end

  it "shows the cover at once as the page will, and puts it back in its place when it stops being one" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    wide = -> { page.evaluate_script("[...document.querySelectorAll('[data-memory-photo]')].map((photo) => photo.offsetWidth > photo.parentElement.offsetWidth / 3)") }

    from_the_menu_of(3, "use_cover")

    expect(photos_on_the_form).to eq([ "The lake", "The pier", "The dock" ])
    expect(wide.call).to eq([ true, false, false ])
    expect(page).to have_css("[role=status]", text: step_text("cover_chosen"), visible: :all)
    expect(memory.resources.reload.select(&:cover?)).to be_empty
    expect(page).to have_button(step_text("more", number: 1), focused: true)
    expect_aaa_in_both_themes
    from_the_menu_of(2, "use_cover")
    expect(photos_on_the_form).to eq([ "The pier", "The dock", "The lake" ])
    expect(wide.call).to eq([ true, false, false ])
    from_the_menu_of(3, "use_cover")
    from_the_menu_of(1, "no_cover")

    expect(photos_on_the_form).to eq([ "The pier", "The dock", "The lake" ])
    expect(wide.call).to eq([ false, false, false ])
  end

  it "only replaces or removes a photo opened larger, where one put in its place opens instead" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    all("[data-photo-face]").first.click
    expect(page).to have_no_button(step_text("remove_one"))
    expect(page).to have_no_field(step_text("use_cover"))
    click_button step_text("more", number: 1)
    expect(all("[role='menuitem']").map(&:text)).to eq([ step_text("replace"), step_text("remove_one") ])
    expect(page).to have_css("[role='menuitem']:focus", text: step_text("replace"))
    expect_aaa_in_both_themes
    page.driver.browser.keyboard.type(:up)
    expect(page).to have_css("[role='menuitem']:focus", text: step_text("remove_one"))
    page.driver.browser.keyboard.type(:escape)

    replace_photo(1, with: files("sharper.jpg").sole)
    expect(page).to have_css("[data-memory-new-photo][data-current]")
    expect(page).to have_field(form_text("alt_label"), with: "The pier")
    expect(page).to have_button(step_text("more", number: 1), focused: true)
    expect_aaa_in_both_themes
    from_the_menu_of(1, "remove_one")

    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(page).to have_button(undo_removing, focused: true)
  end

  it "removes photos in one press, brings the last back first, and lets the rest go when saved" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    pick_photos(*files("shore.jpg"))
    describe_photo(4, "The shore")

    from_the_menu_of(1, "remove_one")
    expect(page).to have_text("#{step_text("removed_one")} #{step_text("removed_stay")}")
    expect(page).to have_button(undo_removing, focused: true)
    expect_aaa_in_both_themes
    all("[data-photo-face]").last.click
    from_the_menu_of(3, "remove_one")
    all("[data-photo-face]").last.click
    from_the_menu_of(2, "remove_one")
    expect(page).to have_text(step_text("removed_other", count: 3))
    expect(memory.resources.reload.count(&:kind_photo?)).to eq(3)
    click_button undo_removing
    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(page).to have_button(step_text("change", number: 2, description: "The lake"), focused: true)
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("#memory-heading")
    expect(order_on_the_page).to eq([ "The dock", "The lake" ])
    expect(memory.resources.reload.select(&:kind_photo?).map(&:alt_text)).to eq([ "The dock", "The lake" ])
  end

  def undo_replacing = "#{step_text("undo")} #{step_text("undo_replacing")}"

  def replace_photo(number, with:)
    from_the_menu_of(number, "replace")
    find("[data-photo-replacement]", visible: :all).set(with)
  end

  it "replaces a photo where it stands, keeping its words, its place and the cover, and can undo it" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    photo_described(memory, "The pier").update!(cover: true, body: "Ours", taken_on: "1998-21", place: "The boathouse", share_details: true)
    replaced = photo_described(memory, "The pier").owned_photo
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    replace_photo(1, with: files("sharper.jpg").sole)

    expect(page).to have_css("[role=status]", text: step_text("replaced"), visible: :all)
    expect(page).to have_no_text(form_text("photos_picked.added_one"))
    expect(page).to have_button(step_text("more", number: 1), focused: true)
    expect(page).to have_css("[data-cover] img[src^='blob:']")
    expect(photos_on_the_form).to eq([ "The pier", "The pier", "The dock", "The lake" ])
    expect(page).to have_css("[data-memory-new-photo] details[data-photo-own-caption][open]", visible: :all)
    expect(page).to have_text("#{step_text("replaced_one")} #{step_text("removed_stay")}")
    expect(page).to have_no_text(step_text("removed_one"))
    expect_aaa_in_both_themes
    click_button undo_replacing
    expect(page).to have_no_css("img[src^='blob:']")
    expect(photos_on_the_form).to eq([ "The pier", "The dock", "The lake" ])
    replace_photo(1, with: files("sharper.jpg").sole)
    replace_photo(2, with: files("dock.jpg").sole)
    expect(page).to have_css("img[src^='blob:']", count: 2)
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("[data-memory-cover] img[alt='The pier']")
    expect(order_on_the_page).to eq([ "The pier", "The dock", "The lake" ])
    photo = photo_described(memory.reload, "The pier")
    expect(photo).to have_attributes(cover: true, body: "Ours", taken_on: "1998-21", place: "The boathouse", share_details: true)
    expect(photo.owned_photo).not_to eq(replaced)
    expect(replaced.reload).to be_ready_to_serve
  end

  it "keeps both when a replaced photo is chosen again from Your photos, with one cover between them" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    photo_described(memory, "The pier").update!(cover: true)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    replace_photo(1, with: files("sharper.jpg").sole)
    expect(page).to have_css("img[src^='blob:']", count: 1)

    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.own")).click
    find("#photo-chooser").check "The pier"
    find("#photo-chooser [data-photo-chooser-target='add']").click

    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(page).to have_css("[data-photo-cover-mark]", count: 1)
    expect(page).to have_css("[data-cover] img[src^='blob:']")
    from_the_menu_of(2, "remove_one")
    click_button undo_removing
    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(page).to have_css("img[src^='blob:']", count: 1)
  end

  it "hands a replaced photo's tags and names to the one that ends up in its place" do
    community = lakeside
    author, ben = member_in(community), member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    pier = photo_described(memory, "The pier")
    pier.tag_with("Boats", by: author)
    named = pier.mention(by: author, person: ben).tap(&:approve!)
    easy = member_in(community).tap { |person| community.memberships.find_by(user: person).update!(mention_setting: "okay") }
    others = [ pier.mention(by: author, person: easy), pier.mention(by: author, person: author), pier.mention(by: author, name: "Old Mr Hale") ]
    declined = pier.mention(by: author, person: member_in(community)).tap(&:unname!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    from_the_menu_of(1, "replace")
    expect(page).to have_css("#replace-photo[open]", text: step_text("replace_moves"))
    expect(page).to have_css("dialog[open]", count: 1)
    expect_aaa_in_both_themes
    click_button step_text("replace_keep")
    expect(page).to have_no_css("#replace-photo[open]")
    expect(page).to have_button(step_text("more", number: 1), focused: true)
    from_the_menu_of(1, "replace")
    click_button step_text("replace_choose")
    expect(page).to have_no_css("#replace-photo[open]")
    find("[data-photo-replacement]", visible: :all).set(files("sharper.jpg").sole)
    expect(page).to have_css("img[src^='blob:']", count: 1)
    expect(page).to have_button(step_text("more", number: 1), focused: true)
    replace_photo(1, with: files("sharpest.jpg").sole)
    expect(page).to have_css("[data-photo-name]", text: "sharpest.jpg", visible: :all)
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("#memory-heading")
    photo = photo_described(memory.reload, "The pier")
    expect(photo).not_to eq(pier)
    expect(Tagging.where(taggable: photo).sole.tag.name).to eq("Boats")
    expect(Mention.where(memory_resource: photo)).to match_array([ named, *others, declined ])
    expect(Mention.count).to eq(5)
    expect(named.reload).to be_pending
    expect(named.expires_at).to be_within(1.hour).of(14.days.from_now)
    expect(others.map { it.reload.state }.uniq).to eq([ "approved" ])
    expect(declined.reload).to be_unnamed
  end

  it "keeps what was typed about a photo's tags when it is replaced" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    pier = photo_described(memory, "The pier")
    %w[Boats summer].each { |name| pier.tag_with(name, by: author) }
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    find("[data-photo-face]").click
    fill_in form_text("tags.heading"), with: "Boats, regatta"

    from_the_menu_of(1, "replace")
    click_button step_text("replace_choose")
    expect(page).to have_no_css("#replace-photo[open]")
    find("[data-photo-replacement]", visible: :all).set(files("sharper.jpg").sole)
    expect(page).to have_css("[data-memory-new-photo][data-current]")
    expect(page).to have_field(form_text("tags.heading"), with: "Boats, regatta")
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(memory.resources.kind_photo.sole.tags.map(&:name)).to contain_exactly("Boats", "regatta")
  end

  it "replaces one still being added when the form can take no more, and keeps it when the new one is too big" do
    stub_const("Memory::Composing::PHOTOS_AT_A_TIME", 2)
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(*files("one.jpg", "two.jpg"))
    describe_photo(1, "The pier")

    replace_photo(1, with: files("three.jpg").sole)
    expect(page).to have_css("[data-photo-name]", text: "three.jpg", visible: :all)
    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(photos_on_the_form.first).to eq("The pier")
    page.execute_script("document.querySelector('[data-memory-form-max-bytes-value]').dataset.memoryFormMaxBytesValue = 1")
    replace_photo(1, with: files("four.jpg").sole)

    expect(page).to have_text(form_text("photos_picked.too_big", name: "four.jpg"))
    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(page).to have_no_button(undo_removing)
  end

  it "leaves a removed photo where it was when the form is left without saving" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    from_the_menu_of(1, "remove_one")
    expect(page).to have_text(step_text("removed_one"))

    visit workspace_memory_path(community, memory)

    expect(order_on_the_page).to eq([ "The pier", "The dock" ])
  end

  it "changes the cover, and takes it off again" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", community: community, author: author)
    photo_described(memory, "The pier").update!(cover: true)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    from_the_menu_of(2, "use_cover")
    expect(page).to have_css("[data-photo-cover-mark]", text: step_text("cover"), count: 1)
    from_the_menu_of(1, "no_cover")
    expect(page).to have_no_css("[data-photo-cover-mark]")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("#memory-heading")
    expect(page).to have_no_css("[data-memory-cover]")
    expect(order_on_the_page).to eq([ "The pier", "The dock" ])
  end

  it "keeps the focus on the photo that moved, and offers no move past the ends" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    from_the_menu_of(2, "move_earlier")

    expect(page).to have_button(step_text("more", number: 1), focused: true)
    click_button step_text("more", number: 1)
    expect(find("[role='menuitem']", text: step_text("move_earlier"))["aria-disabled"]).to eq("true")
    expect(find("[role='menuitem']", text: step_text("move_later"))["aria-disabled"]).to eq("false")
  end

  it "takes a photo being added among the saved ones, its cover included" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    pick_photos(*files("lake.jpg"))
    describe_photo(2, "The lake")

    from_the_menu_of(2, "use_cover")
    pick_photos(*files("shore.jpg"))
    expect(page).to have_css("[data-memory-new-photo]", count: 2)
    describe_photo(3, "The shore")
    expect(photos_on_the_form).to eq([ "The lake", "The pier", "The shore" ])
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("[data-memory-cover] img[alt='The lake']")
    expect(order_on_the_page).to eq([ "The lake", "The pier", "The shore" ])
  end

  it "stands on each photo of the grid, on a phone too" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", "The shore", community: community, author: author)
    sign_in_via_form(author)

    with_viewport(390, 844) do
      visit edit_workspace_memory_path(community, memory)
      from_the_menu_of(4, "use_cover")

      expect(page).to have_css("[data-photo-cover-mark]", text: step_text("cover"), count: 1)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      expect_aaa_in_both_themes
    end
  end

  it "moves a photo to first in one go, after the cover, and stays on it" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", "The shore", community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    from_the_menu_of(4, "move_first")
    expect(photos_on_the_form).to eq([ "The shore", "The pier", "The dock", "The lake" ])
    expect(page).to have_css("[role=status]", text: step_text("moved", number: 1, total: 4), visible: :all)
    expect(page).to have_button(step_text("more", number: 1), focused: true)
    from_the_menu_of(3, "use_cover")
    from_the_menu_of(4, "move_first")
    expect(photos_on_the_form).to eq([ "The dock", "The lake", "The shore", "The pier" ])
    click_button step_text("more", number: 2)
    expect(find("[role='menuitem']", text: step_text("move_first"))["aria-disabled"]).to eq("true")
    page.driver.browser.keyboard.type(:escape)
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("[data-memory-cover] img[alt='The dock']")
    expect(order_on_the_page).to eq([ "The dock", "The lake", "The shore", "The pier" ])
  end
end
