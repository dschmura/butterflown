require "rails_helper"

RSpec.describe "A carousel while the page refreshes itself", type: :system do
  def position = find("[data-carousel-target=status]", visible: :all).text(:all)

  it "stays on the visitor's slide, with the dots and the spoken position in step" do
    visit "/rails/view_components/ui/carousel_component/default"
    click_button "Next slide"
    expect(position).to eq("2 / 3")

    refresh_this_page

    expect(position).to eq("2 / 3")
    expect(page).to have_css("[data-carousel-target=dots] button:nth-child(2)[aria-current=true]")
    expect(page).to have_css("[aria-current=true]", count: 1)
    expect(find("[data-carousel-target=track]", visible: :all)["style"]).to include("translateX(-100%)")
  end

  it "keeps a paused one paused, and its button says so" do
    visit "/rails/view_components/ui/carousel_component/autoplay"
    click_button "Pause"
    expect(page).to have_button("Play")

    refresh_this_page

    expect(page).to have_button("Play")
    expect(page).to have_no_button("Pause")
  end
end
