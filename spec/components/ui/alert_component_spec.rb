# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::AlertComponent, type: :component do
  it "renders a neutral default as a polite status region" do
    render_inline(described_class.new(title: "Heads up"))

    expect(page).to have_css("div[role='status'][aria-live='polite']", text: "Heads up")
  end

  it "raises on variant:, saying which tone to write" do
    { default: :neutral, destructive: :danger, warning: :warning }.each do |variant, tone|
      expect { described_class.new(variant:, title: "Heads up") }
        .to raise_error(ArgumentError, "alert: use tone: #{tone.inspect} instead of variant: #{variant.inspect}")
    end
  end

  it "raises on variant: in production too, where a red alert would turn neutral" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    expect { described_class.new(variant: :danger, title: "Couldn't save") }.to raise_error(ArgumentError)
  end

  describe "tone:" do
    it "renders tone: :neutral on the raised surface as a polite status" do
      render_inline(described_class.new(tone: :neutral, title: "Heads up"))

      expect(page).to have_css("div[role='status'][aria-live='polite'].bg-surface-raised", text: "Heads up")
    end

    it "renders tone: :warning as a polite status on the warning surface" do
      render_inline(described_class.new(tone: :warning, title: "Heads up"))

      expect(page).to have_css("div[role='status'][aria-live='polite'].bg-warning-surface", text: "Heads up")
    end
  end

  it "renders title and description slots" do
    render_inline(described_class.new(tone: :danger)) do |alert|
      alert.with_alert_title { "2 errors" }
      alert.with_alert_description { "Title can't be blank" }
    end

    expect(page).to have_selector(:element, "h5", text: "2 errors")
    expect(page).to have_css("div[data-slot='alert-description']", text: "Title can't be blank")
  end

  it "takes a role for context that must not be announced, and is then no live region" do
    render_inline(described_class.new(tone: :danger, role: :note, title: "Couldn't save"))

    expect(page).to have_css("div[role='note'].bg-danger-surface:not([aria-live])", text: "Couldn't save")
  end

  it "raises on an unknown tone in test" do
    expect { render_inline(described_class.new(tone: :bogus)) }
      .to raise_error(ArgumentError)
  end

  it "passes through html attributes onto the root" do
    render_inline(described_class.new(title: "Heads up", id: "save-alert", data: { testid: "alert" }))

    expect(page).to have_css("div#save-alert[role='status'][data-testid='alert']")
  end

  it "merges a caller-supplied class onto the root without clobbering the variant tokens" do
    render_inline(described_class.new(title: "Heads up", class: "mt-4"))

    expect(page).to have_css("div.mt-4.bg-surface-raised")
  end

  # v0.5.0: a tone-matched severity SVG — a redundant, non-color severity cue
  # (WCAG 1.4.1) for colour-blind users. Decorative (aria-hidden): severity is
  # already conveyed by role/aria-live and the caller's title/description.
  describe "severity icon" do
    it "renders a decorative severity glyph for a signal tone" do
      render_inline(described_class.new(tone: :danger, title: "Couldn't save"))

      expect(page).to have_css("div[role='alert'] > svg[aria-hidden='true'] path", visible: :all)
    end

    it "omits the glyph for the neutral tone (not a signal level)" do
      render_inline(described_class.new(tone: :neutral, title: "Heads up"))

      expect(page).to have_no_css("svg", visible: :all)
    end

    it "suppresses the glyph when icon: false" do
      render_inline(described_class.new(tone: :warning, title: "Heads up", icon: false))

      expect(page).to have_no_css("svg", visible: :all)
    end
  end
end
