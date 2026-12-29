# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Markdown component", type: :system do
  def requested(file)
    page.evaluate_script("performance.getEntriesByType('resource').map((entry) => entry.name)").select { |address| address.end_with?(file) }
  end

  %w[default everything_that_comes_out text_from_a_stranger].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/markdown_component/#{scenario}"

      expect(page).to have_css("p[dir='auto']")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  it "takes the keyboard to the link, the table and the code, in that order" do
    visit "/rails/view_components/ui/markdown_component/everything_that_comes_out"
    add_a_button_after_everything

    stops = Array.new(5) do
      cdp_press("Tab")
      cdp_evaluate("document.activeElement.ariaLabel ?? document.activeElement.textContent")
    end

    expect(stops).to eq([ "https://example.com/print", "Table", "Copy code", "bash", "After" ])
  end

  it "never asks for a stranger's image, and shows a script as text" do
    visit "/rails/view_components/ui/markdown_component/text_from_a_stranger"

    expect(page).to have_text('<script>alert("hello")</script>')
    expect(page).to have_text("A picture of a cat")
    expect(page).to have_no_css("img")
    expect(requested("cat.png")).to be_empty
    expect(page.all("a").map(&:text)).to eq([ "this one" ])
  end
end
