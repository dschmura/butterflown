# frozen_string_literal: true

require "rails_helper"

# A fork that set _brand.css alone found its workspace pages still sky blue (2026-11); #1867 made them follow the brand.
RSpec.describe "what a rebrand recolors, in the developer docs" do
  def retheme_recipe = guide_page_source("developer/ui-patterns")[/^Map Tailwind color families.*?(?=^### )/m]

  it "says beside the retheme recipe that a workspace with no hue of its own follows the brand" do
    expect(retheme_recipe).to include("follows your brand", "hue #{Identity::DEFAULT_HUE}", "(#workspace-branding)")
  end

  it "says a personal workspace takes its color from the neutral family" do
    expect(retheme_recipe).to include("takes its color from the neutral family, `--neutral-*`")
  end

  it "points Forking's brand-colors row at the section on what a rebrand reaches" do
    row = guide_page_source("developer/forking").lines.find { |line| line.start_with?("| Brand colors") }

    expect(row).to include("ui-patterns#what-_brandcss-reaches")
  end
end
