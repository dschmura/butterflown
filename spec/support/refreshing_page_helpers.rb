# A change by one member refreshes every open page in the workspace. The rename is that change here,
# because the new name in the sidebar shows the refresh has landed.
module RefreshingPageHelpers
  def open_subscribed_page(path)
    visit path

    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all, minimum: 2)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
  end

  def refresh_open_pages_of(workspace)
    workspace.update!(name: "Harbor Collective")

    expect(page).to have_css("[id^='workspace-name-heading']", text: workspace.name, wait: 15)
    expect(page).to have_no_css("html[aria-busy=true]")
  end

  # The same refresh on any page, a component preview included. Two frames on, Stimulus has handled it.
  def refresh_this_page
    render_method = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      document.addEventListener("turbo:render", ({ detail }) => {
        requestAnimationFrame(() => requestAnimationFrame(() => done(detail.renderMethod)))
      }, { once: true })
      Turbo.renderStreamMessage('<turbo-stream action="refresh" method="morph"></turbo-stream>')
    JS

    expect(render_method).to eq("morph")
  end

  # Back shows Turbo's own copy of the page, as it was left.
  def leave_and_come_back
    here = page.current_path
    elsewhere = "/rails/view_components/ui/kbd_component/default"
    page.execute_script("Turbo.visit(arguments[0])", elsewhere)
    expect(page).to have_current_path(elsewhere)
    cdp_browser.mouse.move(x: 1100, y: 700) # or the page comes back under the pointer and opens a panel itself

    page.go_back
    expect(page).to have_current_path(here)
    page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(arguments[0]))")
  end

  # In the browser's top layer, with nothing over its middle.
  def on_top?(panel)
    cdp_evaluate(<<~JS)
      (() => {
        const panel = document.querySelector(#{panel.to_json})
        const { left, top, width, height } = panel.getBoundingClientRect()
        return panel.matches(":popover-open") && panel.contains(document.elementFromPoint(left + width / 2, top + height / 2))
      })()
    JS
  end

  def expect_panel_open_on_top(panel)
    expect(page).to have_css(panel)
    expect(page).to have_css("[aria-controls][aria-expanded=true]")
    expect(on_top?(panel)).to be(true)
  end

  def expect_panel_closed(panel)
    expect(page).to have_no_css(panel)
    expect(page).to have_css("[aria-controls][aria-expanded=false]")
  end
end

# A dialog with a new id on each render is swapped for a closed one when the page refreshes itself.
module RefreshingPageRequests
  def expect_the_same_dialogs_twice(path, count:)
    renders = Array.new(2) do
      get path
      Capybara.string(response.body).all("main dialog", visible: :all).pluck(:id)
    end

    expect(renders.first.uniq.size).to eq(count)
    expect(renders.last).to eq(renders.first)
  end
end

RSpec.configure do |config|
  config.include RefreshingPageHelpers, type: :system
  config.include RefreshingPageRequests, type: :request
end
