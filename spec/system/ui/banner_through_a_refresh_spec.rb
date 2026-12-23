require "rails_helper"

RSpec.describe "A dismissed banner while the page refreshes itself", type: :system do
  def dismiss_the_banner
    visit "/rails/view_components/ui/banner_component/dismissible"
    click_button "Dismiss"
    expect(page).to have_no_css("[role=region]")
  end

  it "stays dismissed" do
    dismiss_the_banner

    2.times { refresh_this_page }

    expect(page).to have_no_css("[role=region]")
  end

  it "shows a new message in its place" do
    dismiss_the_banner
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-render", ({ detail }) => {
        detail.newBody.querySelector("[role=region] p, [role=region] div, [role=region]").prepend("Payment failed. ")
      }, { once: true })
    JS

    refresh_this_page

    expect(page).to have_css("[role=region]", text: "Payment failed.")
  end
end
