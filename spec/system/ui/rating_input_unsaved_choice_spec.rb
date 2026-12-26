require "rails_helper"

RSpec.describe "A rating chosen from the keyboard", type: :system do
  def chosen = page.all("button[aria-pressed=true]").map { |star| star["aria-label"] }
  def filled = page.all("button.text-warning-icon").size
  def value_to_send = find("input[name='review[rating]']", visible: :all).value

  def server_shows(value)
    allow(UI::RatingInputComponent).to receive(:new).and_wrap_original { |build, **options| build.call(**options, value: value) }
  end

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

  it "stays when it was made while the form was saving another" do
    choose_two_stars
    save_slowly("input[name='review[rating]']") { click_button "Rate 3 of 5" }

    server_shows 2
    refresh_this_page

    expect(chosen).to eq([ "Rate 3 of 5" ])
    expect(value_to_send).to eq("3")
  end

  it "stays when its save was refused, after the page shows the server's rating again" do
    choose_two_stars
    save_slowly "input[name='review[rating]']", status: 422

    [ 2, 4 ].each do |value|
      server_shows value
      refresh_this_page
    end

    expect(chosen).to eq([ "Rate 2 of 5" ])
    expect(value_to_send).to eq("2")
  end
end
