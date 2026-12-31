# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Toaster component", type: :system do
  %w[default severities with_title danger dismissible].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/toaster_component/#{scenario}"
      page.execute_script("document.querySelectorAll('[data-toaster-target=toast]').forEach((t) => t.dispatchEvent(new PointerEvent('pointerenter')))")

      expect(page).to have_css("[data-toaster-target='toast'][data-open='true']")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  it "a toast added in the browser passes AAA in both themes, at every severity" do
    visit "/rails/view_components/ui/toaster_component/default"
    %w[default info success warning danger].each do |severity|
      page.execute_script("window.dispatchEvent(new CustomEvent('toaster:add', { detail: arguments[0] }))",
        { message: "Five new tours", title: "Saved", severity: severity, duration: 0 })
    end

    expect(page).to have_css("[data-toaster-target='toast'][data-open='true']", text: "Five new tours", count: 5)
    expect_aaa_in_both_themes(include: [ "body" ])
  end
end
