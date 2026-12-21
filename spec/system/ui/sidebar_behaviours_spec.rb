# frozen_string_literal: true

require "rails_helper"

# The real-CSS proofs the modelrails_ui gem's harness can't make (it serves no compiled stylesheet).
RSpec.describe "Sidebar rail tooltip under compiled CSS", type: :system do
  it "reveals the bubble on focus" do
    visit "/rails/view_components/ui/sidebar_component/collapsed"

    # The pointer outlives the example before it; resting over a rail item, it would hover the bubble in.
    move_pointer_off_rail
    expect(settled_bubble_opacity(0.0)).to eq(0.0)

    first("aside nav a").execute_script("this.focus()")

    # It fades in, so settle rather than reading mid-transition.
    expect(settled_bubble_opacity).to eq(1.0)
  end

  # The nav is a scroll container, so an absolute bubble is clipped at the rail edge; `fixed`
  # escapes it. Asserts computed position: getBoundingClientRect reports the unclipped box either way.
  it "escapes the rail's scroll container rather than being clipped inside it" do
    visit "/rails/view_components/ui/sidebar_component/collapsed"

    first("aside nav a").execute_script("this.focus()")
    geometry = page.evaluate_script(<<~JS)
      (() => {
        const bubble = document.querySelector("aside nav a [data-slot=rail-tooltip]")
        return {
          position: getComputedStyle(bubble).position,
          navClipsX: getComputedStyle(document.querySelector("aside nav")).overflowX !== "visible",
          bubbleRight: bubble.getBoundingClientRect().right,
          railRight: document.querySelector("aside").getBoundingClientRect().right
        }
      })()
    JS

    expect(geometry["navClipsX"]).to be(true)
    expect(geometry["position"]).to eq("fixed")
    expect(geometry["bubbleRight"]).to be > geometry["railRight"]
  end

  # Polls until the fade finishes. Returns the last value either way, so a bubble that
  # never appears fails on its actual opacity rather than on a timeout.
  def settled_bubble_opacity(target = 1.0)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    value = bubble_opacity
    value = bubble_opacity while value != target && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    value
  end

  def move_pointer_off_rail
    width, height = page.evaluate_script("[window.innerWidth, window.innerHeight]")
    page.driver.browser.mouse.move(x: width - 5, y: height - 5)
  end

  def bubble_opacity
    page.evaluate_script(
      %{getComputedStyle(document.querySelector("aside nav a [data-slot=rail-tooltip]")).opacity}
    ).to_f
  end
end
