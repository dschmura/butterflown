# frozen_string_literal: true

require "rails_helper"

# Preview-host accessibility + behavior proof for the navbar component.
#
# The hamburger is `md:hidden` — visible only below the md breakpoint — so we resize the window
# to a MOBILE viewport (375×800) before exercising the disclosure: toggle opens the menu (syncs
# aria-expanded), Escape closes + returns focus to the toggle, an outside click closes. NOTE:
# per-spec axe runs AA locally; the AAA 7:1 audit is the CI-only wcag2aaa hook.
RSpec.describe "Navbar component accessibility", type: :system do
  def visit_mobile_navbar
    visit "/rails/view_components/ui/navbar_component/basic"
    page.current_window.resize_to(375, 800)
  end

  def toggle
    find("button[data-navbar-target='toggle']")
  end

  it "renders the nav and the open mobile menu passes AAA in both themes" do
    visit_mobile_navbar

    expect(page).to have_css("nav[aria-label='Main']")
    expect(toggle["aria-expanded"]).to eq("false")
    expect(page).to have_css("[data-navbar-target='menu']", visible: :hidden)

    toggle.click
    expect(toggle["aria-expanded"]).to eq("true")
    expect(page).to have_css("[data-navbar-target='menu']", visible: :visible)

    scope = [ "nav" ]
    expect_aaa_in_both_themes(include: scope)
  end

  it "the hamburger toggles the mobile menu and syncs aria-expanded" do
    visit_mobile_navbar

    expect(page).to have_css("[data-navbar-target='menu']", visible: :hidden)

    toggle.click
    expect(page).to have_css("[data-navbar-target='menu']", visible: :visible)
    expect(toggle["aria-expanded"]).to eq("true")

    toggle.click
    expect(page).to have_css("[data-navbar-target='menu']", visible: :hidden)
    expect(toggle["aria-expanded"]).to eq("false")
  end

  it "Escape closes the menu and returns focus to the hamburger" do
    visit_mobile_navbar

    toggle.click
    expect(page).to have_css("[data-navbar-target='menu']", visible: :visible)

    page.send_keys(:escape)
    expect(page).to have_css("[data-navbar-target='menu']", visible: :hidden)
    expect(toggle["aria-expanded"]).to eq("false")
    expect(page.evaluate_script("document.activeElement.getAttribute('data-navbar-target')")).to eq("toggle")
  end

  it "an outside click closes the menu" do
    visit_mobile_navbar

    toggle.click
    expect(page).to have_css("[data-navbar-target='menu']", visible: :visible)

    cdp_click_at(10, 760)
    expect(page).to have_css("[data-navbar-target='menu']", visible: :hidden)
    expect(toggle["aria-expanded"]).to eq("false")
  end

  it "tabbing out closes the menu" do
    visit_mobile_navbar
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")
    toggle.click
    find("[data-navbar-target='menu'] a", text: "Docs").execute_script("this.focus()")
    expect(page).to have_css("[data-navbar-target='menu']")

    cdp_press("Tab") until focused_text == "Elsewhere"

    expect(page).to have_no_css("[data-navbar-target='menu']")
    expect(toggle["aria-expanded"]).to eq("false")
  end

  it "Escape hides a tooltip under the mouse before it closes the menu" do
    visit_mobile_navbar
    page.evaluate_async_script(<<~JS, ApplicationController.render(inline: '<%= render(UI::TooltipComponent.new(text: "Nine to five", side: :bottom)) { "Opening hours" } %>'))
      document.querySelector("nav").insertAdjacentHTML("afterend", `<main style="padding: 24rem 8rem">${arguments[0]}</main>`)
      requestAnimationFrame(() => requestAnimationFrame(arguments[1]))
    JS
    toggle.click
    find("[aria-describedby]", text: "Opening hours").hover
    expect(page).to have_css("[role=tooltip]", style: { opacity: "1" })

    cdp_press("Escape")
    expect(page).to have_css("[data-dismissed]", text: "Opening hours")
    expect(page).to have_css("[data-navbar-target='menu']")

    cdp_press("Escape")
    expect(page).to have_no_css("[data-navbar-target='menu']")
  end

  it "Escape closes a dialog in the navbar before it closes the menu" do
    visit_mobile_navbar
    toggle.click
    page.execute_script(<<~JS)
      document.querySelector("nav").insertAdjacentHTML("beforeend", "<dialog aria-label='Notice' class='bg-surface-raised'><button class=btn-primary>Got it</button></dialog>")
      document.querySelector("dialog").showModal()
    JS

    cdp_press("Escape")
    expect(page).to have_no_css("dialog[open]")
    expect(page).to have_css("[data-navbar-target='menu']")

    cdp_press("Escape")
    expect(page).to have_no_css("[data-navbar-target='menu']")
  end
end
