require "rails_helper"

RSpec.describe "An open lightbox while the page refreshes itself", type: :system do
  def refresh_the_preview
    page.evaluate_async_script(<<~JS)
      document.addEventListener("turbo:render", () => requestAnimationFrame(arguments[0]), { once: true })
      Turbo.renderStreamMessage('<turbo-stream action="refresh" method="morph"></turbo-stream>')
    JS
  end

  def open_the_last_picture
    visit "/rails/view_components/ui/gallery_component/default"
    click_button "Enlarge Mountain lake"
    expect(page).to have_css("dialog:modal img[alt='Mountain lake']")
  end

  it "stays open and on top with the same picture" do
    open_the_last_picture
    shown = find("dialog:modal img")["src"]

    refresh_the_preview

    expect(page).to have_css("dialog:modal img[alt='Mountain lake']")
    expect(find("dialog:modal img")["src"]).to eq(shown)
    cdp_press("Escape")
    expect(page).to have_no_css("dialog:modal", visible: :all)
    expect(cdp_evaluate("document.activeElement.ariaLabel")).to eq("Enlarge Mountain lake")
  end

  it "leaves a page that still takes clicks" do
    open_the_last_picture

    refresh_the_preview
    within("dialog:modal") { click_button "Close" }
    expect(page).to have_no_css("dialog:modal", visible: :all)
    click_button "Enlarge Forest canopy"

    expect(page).to have_css("dialog:modal img[alt='Forest canopy']")
  end
end
