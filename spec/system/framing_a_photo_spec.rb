require "rails_helper"

# How a photo is turned and cut on the form that holds it. What is then sent of it: spec/requests/framed_photos_spec.rb.
RSpec.describe "Framing a photo on a form", :photos, type: :system, community_members: true, taking_part: true do
  # White on the left and black on the right, so its corner says how it is turned.
  def two_halves
    Vips::Image.black(400, 400, bands: 3).invert.join(Vips::Image.black(400, 400, bands: 3), :horizontal).cast(:uchar).jpegsave_buffer
  end

  def edit_a_photo(**attrs)
    community = lakeside
    author = member_in(community)
    photo = photo_on(community_memory(community, author), by: author, alt_text: "The pier", bytes: two_halves, **attrs)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, photo.memory)
    photo
  end

  def use_elsewhere(photo)
    MemoryResource.create!(memory: community_memory(photo.memory.workspace, photo.contributor), contributor: photo.contributor, kind: "photo", photo_id: photo.photo_id)
  end

  def open_the_photo = click_button(step_text("change", number: 1, description: "The pier"))

  def expect_shape(width, height, of: "[data-current] [data-photo-side] img")
    page.document.synchronize(5, errors: [ Capybara::ExpectationNotMet ]) do
      shape = page.evaluate_script("(({ naturalWidth, naturalHeight }) => [naturalWidth, naturalHeight])(document.querySelector(#{of.to_json}))")
      raise Capybara::ExpectationNotMet, "expected #{[ width, height ]}, shown #{shape}" unless shape == [ width, height ]
    end
  end

  def corner_of(picture)
    page.evaluate_script(<<~JS)
      (() => {
        const canvas = Object.assign(document.createElement("canvas"), { width: 1, height: 1 })
        canvas.getContext("2d").drawImage(document.querySelector(#{picture.to_json}), 0, 0, 20, 20, 0, 0, 1, 1)
        return canvas.getContext("2d").getImageData(0, 0, 1, 1).data[0]
      })()
    JS
  end

  def save_the_changes
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")
  end

  it "turns a photo just chosen a quarter at a time, and the memory shows it that way" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(File.join(Dir.mktmpdir, "pier.jpg").tap { |path| File.binwrite(path, two_halves) })
    click_button step_text("describe_photo", number: 1)
    fill_in form_text("alt_label"), with: "The pier"

    click_button step_text("turn")
    expect_shape(400, 800)
    expect(corner_of("[data-current] [data-photo-side] img")).to be > 200
    expect(page).to have_css("[role=status]", text: step_text("turned"), visible: :all)
    expect(page).to have_button(step_text("turn"), focused: true)
    expect_aaa_in_both_themes
    click_button step_text("turn")
    expect_shape(800, 400)
    expect(corner_of("[data-current] [data-photo-side] img")).to be < 50
    click_button step_text("done")
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("img[alt='The pier']")
    expect(Memory.sole.resources.sole.framing).to eq("180 0 0 10000 10000")
  end

  it "says when four turns have brought a photo back the way it was" do
    edit_a_photo
    open_the_photo

    4.times { click_button step_text("turn") }

    expect(page).to have_css("[role=status]", text: step_text("turned_back"), visible: :all)
    expect_shape(800, 400)
  end

  it "turns what was cut from a photo with it" do
    photo = edit_a_photo(framing: "0 5000 0 5000 5000")
    open_the_photo

    click_button step_text("turn")
    expect_shape(200, 400)
    save_the_changes

    expect(page).to have_css("#memory-heading")
    expect(photo.reload.framing).to eq("90 5000 5000 5000 5000")
  end

  it "still shows a photo turned after a save that was refused" do
    edit_a_photo
    open_the_photo
    click_button step_text("turn")
    expect_shape(400, 800)
    within("[data-current] [data-moment]") do
      fill_in form_text("when.year"), with: "1987"
      select "February", from: form_text("when.part")
      fill_in form_text("when.day"), with: "30"
    end
    save_the_changes

    expect(page).to have_css("[data-photo-refused]")
    expect_shape(400, 800, of: "[data-photo-refused] [data-photo-side] img")
  end

  it "gives another photo none of the turn of the one a refused save lost" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pier, boat = %w[pier.jpg boat.jpg].map { |name| File.join(Dir.mktmpdir, name).tap { |path| File.binwrite(path, two_halves) } }
    pick_photos(pier)
    click_button step_text("describe_photo", number: 1)
    fill_in form_text("alt_label"), with: "The pier"
    click_button step_text("turn")
    expect_shape(400, 800)
    within("[data-current] [data-moment]") do
      fill_in form_text("when.year"), with: "1987"
      select "February", from: form_text("when.part")
      fill_in form_text("when.day"), with: "30"
    end
    click_button step_text("done")
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_css("[data-photo-lost='pier.jpg']")

    attach_file form_text("add_photo"), boat

    expect_shape(800, 400, of: "[data-photo-lost] [data-photo-side] img")
    expect(find("[data-photo-lost] [data-photo-framing]", visible: :all).value).to eq("")
  end

  it "keeps a photo as it was, and says so, when all of it can't be fetched" do
    photo = edit_a_photo
    open_the_photo
    page.execute_script("document.querySelector('[data-photo-framing]').dataset.whole = '/nowhere'")

    click_button step_text("turn")

    expect(page).to have_css("[role=status]:not(.sr-only)", text: step_text("turn_failed"))
    expect_aaa_in_both_themes
    expect(find("[data-photo-framing]", visible: :all).value).to eq(photo.framing.to_s)
  end

  # The browser's own picture loading, held back until it is let go.
  def hold_back_pictures = page.execute_script("window.decodes = HTMLImageElement.prototype.decode; HTMLImageElement.prototype.decode = function () { return new Promise((go) => { window.letGo = go }).then(() => window.decodes.call(this)) }")

  def let_pictures_go = page.execute_script("HTMLImageElement.prototype.decode = window.decodes; window.letGo()")

  it "shows that a slow turn is being made, and turns once for each press" do
    edit_a_photo
    open_the_photo
    hold_back_pictures

    2.times { click_button step_text("turn") }
    expect(page).to have_css("[role=status]:not(.sr-only)", text: step_text("turning"))
    let_pictures_go

    expect(page).to have_css("[role=status].sr-only", text: step_text("turned"), visible: :all)
    expect(framing_kept).to eq([ 180, 0, 0, 10_000, 10_000 ])
    expect_shape(800, 400)
    expect(corner_of("[data-current] [data-photo-side] img")).to be < 50
  end

  it "turns the small picture of it in the writing too" do
    edit_a_photo
    click_button step_text("more", number: 1)
    find("[role='menuitem']", text: form_text("placing.put"), exact_text: true).click
    placed = "lexxy-editor [contenteditable] img"
    expect(page).to have_css(placed)
    open_the_photo

    click_button step_text("turn")

    expect_shape(400, 800, of: placed)
  end

  def crop_text(key) = form_text("photo_crop.#{key}")

  def crop_the_photo
    click_button crop_text("open")
    dialog = opened_form_dialog("crop-photo")
    expect(dialog).to have_css("[data-photo-crop-target='frame']")
    dialog
  end

  # As shares of the whole photo as it is shown, from a corner of the frame or from its middle.
  def drag_the_frame(by:, corner: nil)
    held = corner ? "[data-corner='#{corner}']" : "[data-photo-crop-target='frame']"
    x, y, width, height = page.evaluate_script(<<~JS)
      (() => {
        const [held, whole] = [#{held.to_json}, "[data-photo-crop-target='whole']"].map((part) => document.querySelector(part).getBoundingClientRect())
        return [held.x + held.width / 2, held.y + held.height / 2, whole.width, whole.height]
      })()
    JS
    mouse = page.driver.browser.mouse
    mouse.move(x: x, y: y).down.move(x: x + (by[0] * width), y: y + (by[1] * height), steps: 4).up
  end

  def framing_kept = find("[data-photo-framing]", visible: :all).value.split.map(&:to_i)

  def be_about(*numbers) = match(numbers.map { |number| be_within(60).of(number) })

  it "crops a photo to what the frame is drawn round, and sends the memory's readers only that" do
    photo = edit_a_photo
    open_the_photo
    crop_the_photo
    expect_aaa_in_both_themes

    drag_the_frame(by: [ 0.5, 0.25 ], corner: "left top")
    drag_the_frame(by: [ -0.25, -0.5 ])
    click_button crop_text("use")

    expect(page).to have_no_css("dialog[open]")
    expect(page).to have_button(crop_text("open"), focused: true)
    expect(framing_kept).to be_about(0, 2500, 0, 5000, 7500)
    expect_shape(400, 300)
    save_the_changes
    expect(page).to have_css("#memory-heading")
    expect(photo.reload.framing).to match(/\A0 2\d{3} 0 \d{4} \d{4}\z/)
  end

  it "says a photo is cropped once the dialog has closed, so that it is heard" do
    edit_a_photo
    open_the_photo
    crop_the_photo
    page.execute_script(<<~JS)
      const said = document.querySelector("[data-photo-crop-target='status']")
      new MutationObserver(() => { said.dataset.saidBehind = Boolean(document.querySelector("dialog[open]")) }).observe(said, { childList: true })
    JS

    click_button crop_text("use")

    expect(page).to have_css("[role=status][data-said-behind='false']", text: form_text("photo_crop.script.cropped"), visible: :all)
  end

  it "crops a photo as it is turned, and starts over with all of it" do
    edit_a_photo(framing: "90 0 5000 10000 5000")
    open_the_photo
    crop_the_photo
    expect_shape(400, 800, of: "[data-photo-crop-target='picture']")
    drag_the_frame(by: [ -0.5, 0 ], corner: "right bottom")
    click_button crop_text("use")
    expect_shape(200, 400)
    expect(framing_kept).to be_about(90, 0, 5000, 5000, 5000)

    crop_the_photo
    click_button crop_text("start_over")
    click_button crop_text("use")

    expect_shape(400, 800)
    expect(framing_kept).to eq([ 90, 0, 0, 10_000, 10_000 ])
  end

  def zoom_to(percent)
    find_field(crop_text("zoom")).evaluate_script("(this.value = #{percent}, this.dispatchEvent(new Event('input', { bubbles: true })))")
  end

  def frame_as_shown
    page.evaluate_script("(({ width, height }) => [width, height])(document.querySelector('[data-photo-crop-target=frame]').getBoundingClientRect())")
  end

  it "zooms in on a photo under its frame, which can go on to the parts out of view" do
    edit_a_photo
    open_the_photo
    crop_the_photo
    before = frame_as_shown

    zoom_to 200
    expect(frame_as_shown).to match(before.map { |side| be_within(2).of(side) })
    expect(find_field(crop_text("zoom"))["aria-valuetext"]).to eq("200%")
    expect_aaa_in_both_themes
    drag_the_frame(by: [ 0.3, 0.3 ])
    click_button crop_text("use")

    expect_shape(400, 200)
    expect(framing_kept).to be_about(0, 5000, 5000, 5000, 5000)
  end

  it "stays in the crop when Enter is pressed on Zoom, on a memory's form and a reflection's" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    memory.add_reflection(by: writer, body: "I was in the pit band that night")
    photo_on(memory, by: writer, alt_text: "The pier", bytes: two_halves)
    own = photo_on(community_memory(community, writer), by: writer, alt_text: "The pier", bytes: two_halves).memory
    sign_in_via_form(writer)

    [ edit_workspace_memory_path(community, own), edit_workspace_memory_reflection_path(community, memory) ].each do |form|
      visit form
      open_the_photo
      crop_the_photo
      find_field(crop_text("zoom")).send_keys(:enter)
      click_button crop_text("use")

      expect(page).to have_button(crop_text("open"), focused: true)
      expect(framing_kept).to eq([ 0, 0, 0, 10_000, 10_000 ])
    end
  end

  it "stays open, with its photo, when the page redraws itself" do
    edit_a_photo
    open_the_photo
    crop_the_photo

    page.execute_script(<<~JS)
      document.head.insertAdjacentHTML("beforeend", '<meta name="turbo-refresh-method" content="morph">')
      document.addEventListener("turbo:morph", () => { document.documentElement.dataset.refreshed = "" }, { once: true })
      Turbo.renderStreamMessage('<turbo-stream action="refresh" method="morph"></turbo-stream>')
    JS

    expect(page).to have_css("html[data-refreshed]")
    expect(page).to have_css("dialog[open] [data-photo-crop-target='frame']")
    click_button crop_text("use")
    expect(page).to have_button(crop_text("open"), focused: true)
  end

  def touch(type, *points)
    at = points.map { |id, x, y| { id: id, x: x, y: y } }
    page.driver.browser.page.command("Input.dispatchTouchEvent", type: type, touchPoints: at)
  end

  it "follows the finger that took hold of the frame, whatever a second one does" do
    edit_a_photo(framing: "0 2500 2500 5000 5000")
    open_the_photo
    crop_the_photo
    x, y, width = page.evaluate_script("(({ x, y, width, height }) => [x + width / 2, y + height / 2, width])(document.querySelector('[data-photo-crop-target=frame]').getBoundingClientRect())")
    first, second = [ [ 1, x, y ], [ 2, x + 40, y + 40 ] ]

    touch("touchStart", first)
    touch("touchStart", first, second)
    touch("touchMove", [ 1, x + (width / 5), y ], second)
    touch("touchMove", [ 1, x + (width * 2 / 5), y ])
    touch("touchEnd")
    click_button crop_text("use")

    expect(framing_kept).to be_about(0, 4500, 2500, 5000, 5000)
  end

  it "fits the photo again when a phone is turned, and keeps the crop" do
    edit_a_photo(framing: "0 5000 0 5000 10000")
    open_the_photo
    crop_the_photo
    zoom = find_field(crop_text("zoom")).value

    with_viewport(390, 800) do
      page.document.synchronize(5, errors: [ Capybara::ExpectationNotMet ]) do
        whole, view = page.evaluate_script("['whole', 'view'].map((part) => document.querySelector(`[data-photo-crop-target=${part}]`).clientWidth)")
        raise Capybara::ExpectationNotMet, "the photo is #{whole} wide in #{view}" if whole * 100 / zoom.to_i > view
      end
      expect(find_field(crop_text("zoom")).value).to eq(zoom)
      click_button crop_text("use")
    end

    expect(framing_kept).to eq([ 0, 5000, 0, 5000, 10_000 ])
  end

  it "says the photo is loading until it is there to crop" do
    edit_a_photo
    open_the_photo
    hold_back_pictures

    click_button crop_text("open")

    dialog = opened_form_dialog("crop-photo")
    expect(dialog).to have_css("[role=status]", text: crop_text("loading"))
    expect_aaa_in_both_themes
    let_pictures_go
    expect(dialog).to have_css("[data-photo-crop-target='frame']")
    expect(dialog).to have_no_text(crop_text("loading"))
  end

  it "keeps the frame large enough for a finger on each corner, and one between them" do
    edit_a_photo
    open_the_photo
    crop_the_photo

    drag_the_frame(by: [ 0.9, 0.9 ], corner: "left top")

    expect(frame_as_shown).to all(be >= 3 * 44)
  end

  it "opens a small crop near enough to take hold of, and starts over from far enough to see all of it" do
    edit_a_photo(framing: "0 9000 9000 500 500")
    open_the_photo
    crop_the_photo
    expect(find_field(crop_text("zoom")).value.to_i).to be > 100

    click_button crop_text("start_over")

    expect(find_field(crop_text("zoom")).value).to eq("100")
    click_button crop_text("use")
    expect(framing_kept).to eq([ 0, 0, 0, 10_000, 10_000 ])
  end

  it "crops with buttons alone, each saying where the frame now is" do
    edit_a_photo
    open_the_photo
    crop_the_photo
    find("summary", text: crop_text("without_dragging")).click
    expect_aaa_in_both_themes

    2.times { click_button crop_text("narrower") }
    expect(page).to have_css("dialog [role=status]", text: crop_text("script.wide").sub("%{percent}", "90"), visible: :all)
    click_button crop_text("shorter")
    click_button crop_text("right")
    expect(page).to have_css("dialog [role=status]", text: crop_text("script.across").sub("%{percent}", "5"), visible: :all)
    click_button crop_text("down")
    click_button crop_text("down")
    expect(page).to have_button(crop_text("down"), focused: true)
    click_button crop_text("use")

    expect(framing_kept).to eq([ 0, 500, 500, 9000, 9500 ])
  end

  it "leaves a photo as it was when cropping is cancelled, or all of it can't be fetched" do
    edit_a_photo
    open_the_photo
    crop_the_photo
    before = frame_as_shown
    drag_the_frame(by: [ 0.5, 0.25 ], corner: "left top")
    expect(frame_as_shown).to match([ be_within(2).of(before[0] / 2), be_within(2).of(before[1] * 3 / 4) ])
    click_button crop_text("cancel")
    expect(page).to have_no_css("dialog[open]")

    page.execute_script("document.querySelector('[data-photo-framing]').dataset.whole = '/nowhere'")
    click_button crop_text("open")

    expect(page).to have_css("dialog[open] [role=alert]", text: crop_text("lost"))
    expect(page).to have_no_text(crop_text("loading"))
    expect(page).to have_button(crop_text("use"), disabled: true)
    expect(find("[data-photo-framing]", visible: :all).value).to eq("")
  end

  it "says that turning a photo used elsewhere is for this memory only, and leaves the other as it was" do
    photo = edit_a_photo
    other = use_elsewhere(photo)
    visit edit_workspace_memory_path(photo.memory.workspace, photo.memory)
    open_the_photo
    expect(find("[data-current]")).to have_text("Turning or cropping it changes only this memory, unless you tick the box below.")

    click_button step_text("turn")
    expect_shape(400, 800)
    save_the_changes

    expect(page).to have_css("#memory-heading")
    expect([ photo, other ].map { |used| used.reload.framing }).to eq([ "90 0 0 10000 10000", nil ])
  end

  it "turns a photo the same way in its other memories when that is ticked" do
    photo = edit_a_photo
    open_the_photo
    expect(page).to have_no_field(form_text("photo_framed_everywhere"))
    other = use_elsewhere(photo)
    visit edit_workspace_memory_path(photo.memory.workspace, photo.memory)
    open_the_photo
    click_button step_text("turn")
    expect_shape(400, 800)
    expect(page).to have_unchecked_field(form_text("photo_framed_everywhere"))
    expect_aaa_in_both_themes

    check form_text("photo_framed_everywhere")
    save_the_changes

    expect(page).to have_css("#memory-heading")
    expect([ photo, other ].map { |used| used.reload.framing }).to eq([ "90 0 0 10000 10000" ] * 2)
  end

  it "takes turning away once a photo is replaced by one the browser can't draw" do
    edit_a_photo
    open_the_photo
    expect(page).to have_button(step_text("turn"))

    click_button step_text("more", number: 1)
    find("[role='menuitem']", text: step_text("replace"), exact_text: true).click
    find("[data-photo-replacement]", visible: :all).set(File.join(Dir.mktmpdir, "fog.jpg").tap { |path| File.binwrite(path, "no picture") })

    expect(page).to have_css("[data-current] [data-photo-name]", text: "fog.jpg")
    expect(page).to have_no_button(step_text("turn"))
    expect(page).to have_no_button(crop_text("open"))
  end

  it "offers no turning of a photo the browser can't draw" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(File.join(Dir.mktmpdir, "fog.jpg").tap { |path| File.binwrite(path, "no picture") })
    expect(page).to have_css("[data-photo-undrawn]", text: "fog.jpg")

    click_button step_text("describe_photo", number: 1)

    expect(page).to have_css("[data-current]")
    expect(page).to have_no_button(step_text("turn"))
    expect(page).to have_no_button(crop_text("open"))
  end
end
