require "rails_helper"

RSpec.describe "A rating chosen from the keyboard", type: :system do
  def chosen = page.all("button[aria-pressed=true]").map { |star| star["aria-label"] }
  def filled = page.all("button.text-warning-icon").size
  def value_to_send = find("input[name='review[rating]']", visible: :all).value

  def choose_two_stars
    visit "/rails/view_components/ui/rating_input_component/in_a_form"
    tab_until_focused "button[aria-label='Rate 2 of 5']"
    cdp_press("Enter")
  end

  it "fills the stars and marks the chosen one" do
    choose_two_stars

    expect(filled).to eq(2)
    expect(chosen).to eq([ "Rate 2 of 5" ])
  end

  it "stays when the page refreshes itself before it is saved" do
    choose_two_stars

    refresh_this_page

    expect(filled).to eq(2)
    expect(chosen).to eq([ "Rate 2 of 5" ])
    expect(value_to_send).to eq("2")
  end
end
