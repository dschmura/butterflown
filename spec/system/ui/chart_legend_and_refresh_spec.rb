require "rails_helper"

# Chart.js isn't pinned under test, so a stand-in keeps and reports what it would draw.
RSpec.describe "A chart's legend, and its drawing when the page refreshes itself", type: :system do
  def shown = page.evaluate_script("window.drawn.shown")

  def open_chart(name = "default")
    importmap = Rails.application.importmap
    allow(importmap).to receive(:to_json).and_wrap_original do |map, **options|
      JSON.parse(map.call(**options)).tap { |pins| pins["imports"]["chart.js"] = "/chart_js_stand_in.js" }.to_json
    end
    cdp_intercept("chart_js_stand_in.js") do |request|
      request.respond(responseCode: 200, responseHeaders: { "Content-Type" => "text/javascript" },
        body: Rails.root.join("spec/support/chart_js_stand_in.js").read)
    end
    visit "/rails/view_components/ui/chart_component/#{name}"
    expect(page).to have_css("canvas[width='600']")
  end

  it "hides and shows a series from the keyboard, and says which" do
    open_chart
    tab_until_focused "button[aria-pressed]:last-child"

    cdp_press("Enter")
    expect(page).to have_css("button[aria-pressed=false]", text: "Costs")
    expect(shown.keys).to eq(%w[Revenue])
    expect(outline_is_cut_off?).to be(false)
    expect_aaa_in_both_themes(include: [ "[data-slot=chart]" ])

    cdp_press("Enter")
    expect(page).to have_css("button[aria-pressed=true]", text: "Costs")
    expect(shown.keys).to eq(%w[Revenue Costs])
  end

  it "moves to the new numbers and keeps a hidden series hidden" do
    open_chart
    click_button "Costs"
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-render", ({ detail }) => {
        const canvas = detail.newBody.querySelector("canvas")
        canvas.dataset.chartConfigValue = canvas.dataset.chartConfigValue.replace("[100,200,150]", "[110,210,160]")
      }, { once: true })
    JS

    refresh_this_page

    expect(shown).to eq("Revenue" => [ 110, 210, 160 ])
    expect(page).to have_css("button[aria-pressed=false]", text: "Costs")
    expect(cdp_evaluate("document.querySelector('canvas').width")).to eq(600)
  end

  it "does not make a narrow page scroll sideways when it has many series" do
    offices = Array.new(12) { |i| { label: "Office number #{i + 1}", data: [ 100, 200, 150 ] } }
    allow(UI::ChartComponent).to receive(:new).and_wrap_original { |build, **options| build.call(**options, datasets: offices) }
    cdp_resize(400, 700)
    visit "/rails/view_components/ui/chart_component/default"

    expect(page).to have_css("table th", text: "Office number 12", visible: :all)
    expect(cdp_evaluate("document.documentElement.scrollWidth")).to be <= 400
  end
end
