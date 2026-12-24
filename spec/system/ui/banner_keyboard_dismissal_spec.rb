require "rails_helper"

RSpec.describe "Dismissing a banner from the keyboard", type: :system do
  def show_a_banner_above_a_link
    visit "/rails/view_components/ui/banner_component/dismissible"
    page.execute_script(<<~JS)
      document.querySelector("[role=region]").insertAdjacentHTML("beforebegin", '<a href="#before">Before</a>')
      document.querySelector("[role=region]").insertAdjacentHTML("afterend", '<a href="#after">After</a>')
    JS
  end

  it "keeps the place, so Tab goes on to what comes after it" do
    show_a_banner_above_a_link
    tab_until_focused "[role=region] button"

    cdp_press("Enter")
    expect(page).to have_no_css("[role=region]")
    expect(cdp_evaluate("document.activeElement.previousElementSibling?.matches('[role=region]')")).to be(true)
    cdp_press("Tab")

    expect(cdp_evaluate("document.activeElement.textContent")).to eq("After")
  end
end
