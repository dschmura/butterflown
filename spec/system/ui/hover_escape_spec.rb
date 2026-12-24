require "rails_helper"

RSpec.describe "Tooltips and hover cards under the mouse", type: :system do
  def card(state) = "[data-controller=floating][data-state=#{state}]"

  def visit_with_focus_elsewhere(component)
    visit "/rails/view_components/ui/#{component}_component/basic"
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")
    find_button("Elsewhere").execute_script("this.focus()")
  end

  it "Escape hides a tooltip and leaves focus where it is" do
    visit_with_focus_elsewhere "tooltip"
    find("[data-controller=floating]").hover
    expect(page).to have_css("[role=tooltip]", style: { opacity: "1" })

    cdp_press("Escape")

    expect(page).to have_css("[role=tooltip]", style: { opacity: "0" }, visible: :all)
    expect(focused_text).to eq("Elsewhere")
  end

  it "Escape closes a hover card and leaves focus where it is" do
    visit_with_focus_elsewhere "hover_card"
    find_link("@dave").hover
    expect(page).to have_css(card("open"))

    cdp_press("Escape")

    expect(page).to have_css(card("closed"))
    expect(focused_text).to eq("Elsewhere")
  end

  it "the mouse passing over a hover card leaves it open while focus is in it" do
    visit "/rails/view_components/ui/hover_card_component/basic"
    2.times { cdp_press("Tab") }
    expect(focused_text).to eq("View profile")

    find_link("@dave").hover
    cdp_browser.mouse.move(x: 1100, y: 1000)
    sleep 0.3 # longer than the wait before a card the mouse left closes

    expect(page).to have_css(card("open"))
    expect(focused_text).to eq("View profile")
  end
end
