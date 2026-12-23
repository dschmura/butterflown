# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::LinkComponent, type: :component do
  it "is an underlined link that opens in place" do
    render_inline(described_class.new("Read the guide", href: "/guide"))

    expect(page).to have_link("Read the guide", href: "/guide", exact_text: true)
    expect(page).to have_css("a.underline.focus-ring:not([target])")
  end

  it "says that an external link opens a new tab, with an icon and in words" do
    render_inline(described_class.new("Read the guide", href: "https://example.com", external: true))

    expect(page).to have_css("a[target='_blank'][rel='noopener'] svg")
    expect(page).to have_css("a > span.sr-only", text: I18n.t!("modelrails_ui.link.new_tab"))
  end

  it "marks the page the reader is on" do
    render_inline(described_class.new("Settings", href: "/settings", current: true))

    expect(page).to have_css("a[aria-current='page']", exact_text: "Settings")
  end

  it "refuses a link with no text or nowhere to go" do
    expect { render_inline(described_class.new(href: "/guide")) }.to raise_error(ArgumentError, /text/)
    expect { described_class.new("Read the guide", href: nil) }.to raise_error(ArgumentError, /href/)
  end
end
