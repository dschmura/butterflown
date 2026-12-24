require "rails_helper"

RSpec.describe "A carousel from the keyboard", type: :system do
  def slide_shown = find("[data-carousel-target=dots] button[aria-current=true]")["aria-label"]
  def move_the_mouse_away = cdp_browser.mouse.move(x: 1300, y: 1300)

  def open_one_that_turns_every_half_second
    allow(UI::CarouselComponent).to receive(:new).and_wrap_original { |build, **options| build.call(**options, autoplay: 500) }
    visit "/rails/view_components/ui/carousel_component/autoplay"
    move_the_mouse_away
  end

  def slides_over_two_turns
    Array.new(6) do
      sleep 0.2 # gives the timer two turns in which to wrongly move
      slide_shown
    end.uniq
  end

  it "holds Pause after focus and the mouse have left" do
    open_one_that_turns_every_half_second
    tab_until_focused "[data-carousel-target=pause]"
    cdp_press("Enter")
    page.execute_script("document.activeElement.blur()")

    expect(page).to have_button("Play")
    expect(slides_over_two_turns.size).to eq(1)
  end

  it "says Play and plays when the visitor asked for less motion" do
    cdp_emulate_reduced_motion
    open_one_that_turns_every_half_second
    expect(slides_over_two_turns).to eq([ "Go to slide 1" ])

    click_button "Play"

    expect(page).to have_button("Pause")
    move_the_mouse_away
    page.execute_script("document.activeElement.blur()")
    expect(page).to have_css("[data-carousel-target=dots] button:nth-child(2)[aria-current=true]")
  end

  it "reaches only the slide in view" do
    visit "/rails/view_components/ui/carousel_component/default"
    expect(page).to have_css("[aria-roledescription=slide]:not([inert])", count: 1)

    click_button "Next slide"

    expect(page).to have_css("[aria-roledescription=slide]:nth-child(2):not([inert])")
    expect(page).to have_css("[aria-roledescription=slide][inert]", count: 2, visible: :all)
  end

  it "comes back with the Back button on the slide it was left on" do
    visit "/rails/view_components/ui/carousel_component/default"
    click_button "Next slide"

    leave_and_come_back

    expect(slide_shown).to eq("Go to slide 2")
    expect(page).to have_css("[data-carousel-target=status]", exact_text: "2 / 3", visible: :all)
  end
end
