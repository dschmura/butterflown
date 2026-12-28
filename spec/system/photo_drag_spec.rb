require "rails_helper"

RSpec.describe "Dragging a photo on a memory's form", :photos, type: :system, community_members: true, taking_part: true do
  # The browser starts a drag of its own only for a real hand, so the events are sent as it would send them.
  def drag(from, to, by: "img", let_go: true)
    page.execute_script(<<~JS, photo_numbered(from), photo_numbered(to), by, let_go)
      const [photo, onto, handle, letGo] = arguments
      const carried = new DataTransfer()
      const send = (type, element) => element.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: carried }))
      photo.querySelector(handle).dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }))
      if (photo.draggable) {
        send("dragstart", photo)
        send("dragover", onto)
        if (letGo) send("drop", onto)
        send("dragend", photo)
      }
    JS
  end

  def photo_numbered(number) = all("[data-memory-photo], [data-memory-new-photo]")[number - 1]

  def order = page.evaluate_script("[...document.querySelectorAll('[data-memory-photo] input[name$=\"[alt_text]\"]')].map((field) => field.value)")

  def editing(*descriptions)
    community = lakeside
    author = member_in(community)
    memory = memory_with(*descriptions, community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    expect(page).to have_button(step_text("more", number: 1))
  end

  it "takes the place of the one it is let go on, either way, and is saved there" do
    editing("The pier", "The dock", "The lake")

    drag(1, 3)
    expect(order).to eq([ "The dock", "The lake", "The pier" ])
    expect(page).to have_css("[role=status]", text: step_text("moved", number: 3, total: 3), visible: :all)
    drag(2, 1)
    expect(order).to eq([ "The lake", "The dock", "The pier" ])
    expect(page).to have_no_css("[data-dragged], [data-drop-here], fieldset[draggable]")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("#memory-heading")
    expect(all("[data-photo-grid] button img").map { |image| image["alt"] }).to eq([ "The lake", "The dock", "The pier" ])
  end

  it "moves nothing when it is let go elsewhere, or picked up by its fields" do
    editing("The pier", "The dock")

    drag(1, 2, let_go: false)
    drag(1, 2, by: "input[name$='[alt_text]']")

    expect(order).to eq([ "The pier", "The dock" ])
    expect(page).to have_no_css("[data-dragged], [data-drop-here]")
  end

  it "works in the grid of four or more, and says how" do
    editing("The pier", "The dock", "The lake", "The shore")

    drag(4, 1, by: "[data-photo-face]")

    expect(order).to eq([ "The shore", "The pier", "The dock", "The lake" ])
    expect(page).to have_text(step_text("drag"))
    expect_aaa_in_both_themes
  end
end
