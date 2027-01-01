require "rails_helper"

RSpec.describe "Dating and describing several photos", :photos, type: :system, community_members: true, taking_part: true do
  def several_photos(count, folder: Dir.mktmpdir)
    Array.new(count) { |n| File.join(folder, "lake-#{n + 1}.jpg").tap { |path| File.binwrite(path, jpeg_with_location) } }
  end

  def new_form_with(count, community: lakeside)
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(*several_photos(count))
    expect(page).to have_css("[data-memory-new-photo]", count: count)
  end

  def description = find_field(form_text("alt_label"))

  def saved_photos = Memory.sole.own_parts.select(&:kind_photo?)

  it "shows any number as thumbnails, and opens the one pressed larger, with its fields" do
    new_form_with(2)
    expect(page).to have_no_field(form_text("alt_label"))
    expect(page).to have_no_field(step_text("select", number: 1))
    expect_aaa_in_both_themes

    all("[data-photo-face]").last.click

    expect(page).to have_text(step_text("position", number: 2, total: 2))
    expect(page).to have_field(form_text("alt_label"), count: 1, focused: true)
    expect_aaa_in_both_themes
    click_button step_text("done")
    expect(page).to have_button(step_text("describe_photo", number: 2), focused: true)
  end

  it "shows one pencil over the whole picture, to a mouse and to the keyboard" do
    new_form_with(2)
    cue = "[data-photo-open] [aria-hidden] > .rounded-full"
    expect(page).to have_no_css(cue)

    all("[data-photo-face]").last.hover
    expect(page).to have_css(cue, count: 1)
    centres = page.evaluate_script(<<~JS)
      ["[data-photo-face]", "[data-photo-open] [aria-hidden] > .rounded-full"].map((shown) => {
        const { left, width, top, height } = [...document.querySelectorAll(shown)].at(-1).getBoundingClientRect()
        return [Math.round(left + width / 2), Math.round(top + height / 2)]
      })
    JS
    expect(centres.uniq.size).to eq(1)
    expect_aaa_in_both_themes

    find_field(type: "text", match: :first).hover
    expect(page).to have_no_css(cue)
    find_button(step_text("more", number: 1)).send_keys(:tab)
    expect(page).to have_button(step_text("describe_photo", number: 1), focused: true)
    expect(page).to have_css(cue, count: 1)
    page.driver.browser.keyboard.type(:enter)
    expect(page).to have_text(step_text("position", number: 1, total: 2))
  end

  def tops = page.evaluate_script("[...document.querySelectorAll('[data-photo-face]')].map((face) => Math.round(face.getBoundingClientRect().top))")

  it "keeps the photos small, says which need a few words, and adds more from the end of the row" do
    new_form_with(4)
    expect(tops.uniq.size).to eq(1)
    expect(page).to have_text(step_text("needs_words"), count: 4)

    click_button step_text("describe_photo", number: 1)
    description.send_keys("Skates")
    click_button step_text("done")

    expect(page).to have_text(step_text("needs_words"), count: 3)
    expect(page).to have_button(step_text("describe_more_other", count: 3))
    expect(page).to have_css("[data-photo-steps-target='list'] button", text: form_text("add_photos"), count: 1)
    expect(page).to have_button(form_text("add_photos"), count: 1)
    with_viewport(390, 844) do
      expect(tops.uniq.size).to eq(2)
      expect_aaa_in_both_themes
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    end
  end

  it "ends an open photo under its own fields, and keeps the memory's buttons away until then" do
    new_form_with(2)
    choose_audience "community"
    share = form_text("audience_line.save_community")
    expect(page).to have_button(share)

    click_button step_text("describe_photo", number: 1)

    expect(page).to have_no_button(share)
    expect(page).to have_no_link(form_text("cancel"))
    expect(page).to have_no_button(form_text("add_photos"))
    expect(page).to have_text(step_text("done_hint"))
    description.send_keys("Skates", :tab)
    expect(page.evaluate_script(<<~JS)).to be(true)
      document.querySelector("[data-photo-steps-target='finish']").getBoundingClientRect().top >=
        document.querySelector("[data-current]").getBoundingClientRect().bottom
    JS
    click_button step_text("done")
    expect(page).to have_button(share)
    expect(page).to have_button(form_text("add_photos"))
    expect(page).to have_button(step_text("change", number: 1, description: "Skates"), focused: true)
    expect(Memory.count).to eq(0)
  end

  def gap_between(one, other)
    left, right = [ one, other ].map { |name| find("[data-photo-steps-target='finish'] button", text: step_text(name)).rect }
    right["x"] - (left["x"] + left["width"])
  end

  it "leads on to the next photo, and at the last one to the end" do
    new_form_with(2)
    click_button step_text("describe_photo", number: 1)

    main = "[data-photo-steps-target='finish'] .btn-primary"
    expect(page).to have_css(main, count: 1, text: step_text("next"))
    expect(page).to have_button(step_text("previous"), disabled: true)
    expect(gap_between("next", "done")).to be > 100
    click_button step_text("next")
    expect(page).to have_css(main, count: 1, text: step_text("done"))
    expect(page).to have_button(step_text("next"), disabled: true)
    expect_aaa_in_both_themes
    click_button step_text("previous")
    expect(page).to have_css(main, count: 1, text: step_text("next"))
  end

  def beside_its_fields?
    page.evaluate_script(<<~JS)
      (() => {
        const photo = document.querySelector("[data-current]")
        const box = (selector) => photo.querySelector(selector).getBoundingClientRect()
        return ["[data-memory-form-target='description']", "[role=group]"].every((fields) => box(fields).left >= box("[data-photo-side]").right)
      })()
    JS
  end

  it "sets an open photo beside its fields where there is room, and above them on a phone" do
    community = lakeside
    author = member_in(community)
    upload = { kind: "photo", photo: Rack::Test::UploadedFile.new(several_photos(1).first, "image/jpeg") }
    memory = community.post_memory(author: author, resources: [ upload ]).tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    pick_photos(*several_photos(1))

    [ 1, 2 ].each do |number|
      click_button step_text("describe_photo", number: number)
      expect(page).to have_css("h3", text: step_text("appears"), exact_text: true)
      expect(find("[data-current]")).to have_css("[role=group]", text: step_text("in_this_memory"))
      expect(beside_its_fields?).to be(true)
      with_viewport(390, 844) do
        expect(beside_its_fields?).to be(false)
        expect(page.evaluate_script("document.querySelector('[data-current]').getBoundingClientRect().right <= innerWidth")).to be(true)
      end
      expect_aaa_in_both_themes
      click_button step_text("done")
    end
  end

  it "asks whether to show when and where only once there is one to show" do
    new_form_with(2)
    click_button step_text("describe_photo", number: 1)
    expect(page).to have_no_field(form_text("share_details_label"))

    fill_in form_text("taken_on_label"), with: "Winter 1987"
    check form_text("share_details_label")
    fill_in form_text("taken_on_label"), with: ""

    expect(page).to have_checked_field(form_text("share_details_label"))
    uncheck form_text("share_details_label")
    expect(page).to have_no_field(form_text("share_details_label"))
  end

  it "offers a caption for this memory alone, folded away until there is one" do
    new_form_with(2)
    click_button step_text("describe_photo", number: 1)
    description.send_keys("The dock")
    expect(page).to have_no_field(form_text("own_caption_label"))

    find("summary", text: form_text("own_caption"), exact_text: true).click
    fill_in form_text("own_caption_label"), with: "Where we said goodbye"
    expect(find("[data-current]").text.index(form_text("own_caption"))).to be < find("[data-current]").text.index(form_text("about_photo"))
    expect_aaa_in_both_themes
    click_button step_text("done")
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(saved_photos.map(&:body)).to contain_exactly("Where we said goodbye", be_blank)
    visit edit_workspace_memory_path(Memory.sole.workspace, Memory.sole)
    click_button step_text("change", number: 1, description: "The dock")
    expect(page).to have_field(form_text("own_caption_label"), with: "Where we said goodbye")
  end

  def as_seen = find("[data-current] [data-photo-as-seen]", visible: :all).text

  it "shows under an open photo what others will read there, as it is written" do
    new_form_with(2)
    click_button step_text("describe_photo", number: 1)
    expect(as_seen).to eq("")

    description.send_keys("The dock")
    fill_in form_text("taken_on_label"), with: "Winter 1987"
    find("[data-current]").fill_in form_text("place_label"), with: "The pond"
    expect(as_seen).to eq("The dock")
    check form_text("share_details_label")
    expect(as_seen).to eq("The dock\nWinter 1987 · The pond")
    find("summary", text: form_text("own_caption"), exact_text: true).click
    fill_in form_text("own_caption_label"), with: "Where we said goodbye"

    expect(as_seen).to eq("Where we said goodbye\nWinter 1987 · The pond")
    expect_aaa_in_both_themes
    click_button step_text("next")
    expect(as_seen).to eq("")
  end

  it "never sends the memory when Enter is pressed in an open photo's other boxes" do
    new_form_with(2)
    choose_audience "only_me"
    click_button step_text("describe_photo", number: 1)
    find("summary", text: form_text("own_caption"), exact_text: true).click

    %w[own_caption_label taken_on_label place_label].each { |label| find("[data-current]").find_field(form_text(label)).send_keys("1987", :enter) }

    expect(page).to have_text(step_text("position", number: 1, total: 2))
    expect(page).to have_field(form_text("place_label"), with: "1987", focused: true)
    expect(Memory.count).to eq(0)
  end

  it "goes back to all the photos from above the open one too" do
    new_form_with(2)
    click_button step_text("describe_photo", number: 2)

    click_button step_text("all")

    expect(page).to have_button(step_text("describe_photo", number: 2), focused: true)
  end

  it "has no neighbours to step to when a photo is alone" do
    new_form_with(1)

    click_button step_text("describe_photo", number: 1)

    expect(page).to have_field(form_text("alt_label"), focused: true)
    expect(page).to have_no_button(step_text("next"))
    expect(page).to have_no_button(step_text("all"))
    expect(page).to have_button(step_text("done"))
  end

  it "shows four or more as a grid, and gives those ticked one date and place" do
    new_form_with(5)

    expect(page).to have_no_field(form_text("alt_label"))
    expect(page).to have_button(step_text("describe_other", count: 5))
    check step_text("select", number: 1)
    check step_text("select", number: 3)
    expect(page).to have_css("[role=status]", text: step_text("selected_other", count: 2), visible: :all)
    fill_in step_text("when"), with: "Winter 1987"
    fill_in step_text("where"), with: "The pond"
    check step_text("share")
    expect_aaa_in_both_themes
    click_button step_text("apply_other", count: 2)

    expect(page).to have_text("Winter 1987 · The pond", count: 2)
    expect(page).to have_no_field(step_text("when"))
    expect(page).to have_unchecked_field(step_text("select", number: 1))
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(saved_photos.map(&:taken_on)).to eq([ "Winter 1987", nil, "Winter 1987", nil, nil ].map(&:to_s))
    expect(saved_photos.map(&:share_details)).to eq([ true, false, true, false, false ])
  end

  it "leaves what a photo already has when a box is left blank" do
    new_form_with(4)
    check step_text("select", number: 1)
    fill_in step_text("when"), with: "1987"
    click_button step_text("apply_one")
    click_button step_text("select_all")
    expect(page).to have_field(step_text("when"), with: "")

    fill_in step_text("where"), with: "The pond"
    find_field(step_text("where")).send_keys(:enter)

    expect(page).to have_text("1987 · The pond", count: 1)
    expect(page).to have_text("The pond", count: 4)
    expect(Memory.count).to eq(0)
  end

  it "describes them one at a time, Enter going on to the next, and back to the grid after the last" do
    new_form_with(4)

    click_button step_text("describe_other", count: 4)
    expect(page).to have_text(step_text("position", number: 1, total: 4))
    expect(page).to have_field(form_text("alt_label"), count: 1, focused: true)
    expect_aaa_in_both_themes
    [ "Skates", "The fort", "Cocoa" ].each.with_index(2) do |words, following|
      description.send_keys(words, :enter)
      expect(page).to have_text(step_text("position", number: following, total: 4))
    end
    click_button step_text("previous")
    expect(page).to have_field(form_text("alt_label"), with: "Cocoa")
    click_button step_text("next")
    description.send_keys("The hill", :enter)

    expect(page).to have_no_field(form_text("alt_label"))
    expect(page).to have_no_css("[data-photo-steps-target='describe']")
    expect(page).to have_button(step_text("change", number: 2, description: "The fort"))
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(saved_photos.map(&:alt_text)).to eq([ "Skates", "The fort", "Cocoa", "The hill" ])
  end

  it "opens the first photo still to be described when sharing needs it" do
    new_form_with(4)
    click_button step_text("describe_photo", number: 1)
    description.send_keys("Skates")
    click_button step_text("done")
    choose_audience "community"

    click_button form_text("audience_line.save_community")

    expect(page).to have_text(step_text("position", number: 2, total: 4))
    expect(page).to have_text(form_text("alt_missing"))
    expect(page).to have_field(form_text("alt_label"), focused: true)
    expect(Memory.count).to eq(0)
  end

  it "numbers the rest again when one is taken out, and leaves dating to each photo at three" do
    new_form_with(5)
    click_button step_text("describe_photo", number: 2)

    click_button step_text("remove_one")

    expect(page).to have_field(step_text("select", number: 4))
    expect(page).to have_no_field(step_text("select", number: 5))
    click_button step_text("describe_photo", number: 4)
    click_button step_text("remove_one")
    expect(page).to have_css("[data-photo-face]", count: 3)
    expect(page).to have_no_field(step_text("select", number: 1))
  end

  it "shows every block again after a refused save, so the summary's links lead somewhere" do
    community = lakeside
    new_form_with(4, community: community)
    pick_photos(File.join(Dir.mktmpdir, "huge.png").tap { |path| File.binwrite(path, png_declaring(10_000, 10_001)) })

    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(page).to have_field(form_text("alt_label"), count: 5)
    expect(page).to have_no_css("[data-photo-steps-target='describe']")
  end

  it "works on a phone for a memory's saved photos, one of them removed" do
    community = lakeside
    author = member_in(community)
    uploads = several_photos(4).map { |path| { kind: "photo", photo: Rack::Test::UploadedFile.new(path, "image/jpeg") } }
    memory = community.post_memory(author: author, resources: uploads).tap(&:save!)
    sign_in_via_form(author)

    with_viewport(320, 720) do
      visit edit_workspace_memory_path(community, memory)
      click_button step_text("describe_photo", number: 4)
      click_button step_text("remove_one")

      expect(page).to have_text(step_text("removed_one"))
      expect(page).to have_button(step_text("describe_other", count: 3))
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    end
    with_viewport(390, 844) do
      visit edit_workspace_memory_path(community, memory)
      expect(page).to have_button(step_text("describe_other", count: 4))
      expect_aaa_in_both_themes
    end
  end

  it "does the same for a reflection, whose photos all need describing" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_reflection_path(community, memory)
    write_words I18n.t("workspaces.memories.reflections.form.words_label"), with: "I was there too."
    pick_photos(*several_photos(4))
    check step_text("select", number: 2)

    click_button I18n.t("workspaces.memories.reflections.form.save")

    expect(page).to have_text(step_text("position", number: 1, total: 4))
    expect(page).to have_field(form_text("alt_label"), focused: true)
    expect(page).to have_text(form_text("alt_missing"))
    expect(page).to have_no_button(I18n.t("workspaces.memories.reflections.form.save"))
    click_button step_text("done")
    expect(page).to have_button(I18n.t("workspaces.memories.reflections.form.save"))
  end
end
