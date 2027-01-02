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
    expect(page).to have_css("[role=status]", text: step_text("turned", number: 90), visible: :all)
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

  it "turns what was cut from a photo with it" do
    photo = edit_a_photo(framing: "0 5000 0 5000 5000")
    open_the_photo

    click_button step_text("turn")
    expect_shape(200, 400)
    save_the_changes

    expect(page).to have_css("h1", text: photo.memory.title)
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

  it "keeps a photo as it was, and says so, when all of it can't be fetched" do
    photo = edit_a_photo
    open_the_photo
    page.execute_script("document.querySelector('[data-photo-framing]').dataset.whole = '/nowhere'")

    click_button step_text("turn")

    expect(page).to have_css("[role=status]", text: step_text("turn_failed"), visible: :all)
    expect(find("[data-photo-framing]", visible: :all).value).to eq(photo.framing.to_s)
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

  it "offers no turning of a photo the browser can't draw" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(File.join(Dir.mktmpdir, "fog.jpg").tap { |path| File.binwrite(path, "no picture") })
    expect(page).to have_css("[data-photo-undrawn]", text: "fog.jpg")

    click_button step_text("describe_photo", number: 1)

    expect(page).to have_css("[data-current]")
    expect(page).to have_no_button(step_text("turn"))
  end
end
