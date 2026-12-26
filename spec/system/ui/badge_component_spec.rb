# frozen_string_literal: true

require "rails_helper"

# `outline` and `ghost` have no fill of their own, so their contrast depends on the page behind them.
# The preview page's surface is the lightest one in the dark theme, which is the hardest case.
RSpec.describe "Badge component accessibility", type: :system do
  badge_preview = "/rails/view_components/ui/badge_component"

  # variant scenario => the element the badge renders as on that preview.
  # `link_href` passes `href:` so the component renders an <a>; every other
  # variant renders a <span>.
  {
    "default"     => "span",
    "secondary"   => "span",
    "neutral"     => "span",
    "info"        => "span",
    "success"     => "span",
    "warning"     => "span",
    "danger"      => "span",
    "outline"     => "span",
    "ghost"       => "span",
    "link"        => "span",
    "link_href"   => "a"
  }.each do |scenario, element|
    it "#{scenario} renders a <#{element}> and passes AAA in both themes" do
      visit "#{badge_preview}/#{scenario}"

      # The badge is the only element of its kind inside the preview body, but
      # scope the matcher to the rounded-full pill class to be precise.
      expect(page).to have_css("#{element}.rounded-full")

      # Scope to the badge subtree so host-chrome best-practice advisories are
      # out of scope. NO color-contrast exclude — a real contrast failure on the
      # badge (any variant, either theme) still fails this spec.
      scope = [ "#{element}.rounded-full" ]
      expect_aaa_in_both_themes(include: scope)
    end
  end

  it "showcase renders every proven cell and passes AAA in both themes" do
    visit "#{badge_preview}/showcase"

    # All 10 proven cells render; scope the audit to the showcase subtree so
    # host-chrome best-practice advisories stay out (no color-contrast exclude).
    expect(page).to have_css("[data-showcase=badge] span.rounded-full", minimum: 10)
    scope = [ "[data-showcase=badge]" ]
    expect_aaa_in_both_themes(include: scope)
  end
end
