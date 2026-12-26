# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::BadgeComponent, type: :component do
  it "renders a span with the label by default" do
    render_inline(described_class.new("New"))

    expect(page).to have_css("span", text: "New")
  end

  it "renders the default variant with AAA semantic tokens" do
    render_inline(described_class.new("New"))

    expect(page).to have_css("span.bg-interactive")
    expect(page).to have_css("span.text-text-on-interactive")
  end

  # The canonical `danger` signal uses the TINTED treatment (soft danger-surface +
  # saturated text-danger + danger-border), not a solid fill. text-danger on
  # bg-danger-surface is AAA-proven on the toast cards; never raw palette / text-white.
  # A bare span is non-focusable — focus-ring lives only on the href (link) path,
  # never baked into BASE (gem #147: a focus-ring on a non-focusable span is the
  # box-shadow/focus-affordance-on-a-non-focusable construct .modelrails_ui/agent-rules.md forbids).
  it "renders danger as a tinted danger surface (not text-white)" do
    render_inline(described_class.new("Error", variant: :soft, tone: :danger))

    expect(page).to have_css("span.bg-danger-surface.text-danger.border-danger-border")
    expect(page).not_to have_css("span.focus-ring")
    expect(page).not_to have_css("span.text-white")
  end

  # Signal levels use the TINTED treatment (soft *-surface background + saturated
  # text-<level> + *-border), matching the alert + toast cards. The --color-<level>
  # base tokens are TEXT colors (dark in light mode), so a solid bg-<level> fill reads
  # as a muddy dark chip — e.g. bg-warning is amber-900 (a dark brown), nothing like
  # "warning." Only AAA semantic tokens, never raw palette.
  it "renders the signal levels with tinted semantic surfaces" do
    render_inline(described_class.new("Info", variant: :soft, tone: :info))
    expect(page).to have_css("span.bg-info-surface.text-info.border-info-border")

    render_inline(described_class.new("Done", variant: :soft, tone: :success))
    expect(page).to have_css("span.bg-success-surface.text-success.border-success-border")

    render_inline(described_class.new("Pending", variant: :soft, tone: :warning))
    expect(page).to have_css("span.bg-warning-surface.text-warning.border-warning-border")

    expect(page).not_to have_css("span.text-white")
  end

  it "renders the shapes that carry no signal" do
    render_inline(described_class.new("Tag", variant: :soft, tone: :primary))
    expect(page).to have_css("span.bg-interactive-subtle.text-interactive")

    render_inline(described_class.new("Tag", variant: :outline, tone: :neutral))
    expect(page).to have_css("span.border-border.text-text-heading")

    render_inline(described_class.new("Tag", variant: :ghost, tone: :neutral))
    expect(page).to have_css("span", text: "Tag")
    expect(page).to have_no_css("span.bg-interactive")

    render_inline(described_class.new("Tag", variant: :link))
    expect(page).to have_css("span.text-interactive.underline-offset-4")
  end

  it "raises on an old name, saying what to write" do
    { secondary: "variant: :soft, tone: :primary", destructive: "variant: :soft, tone: :danger",
      warning: "variant: :soft, tone: :warning", outline: "variant: :outline, tone: :neutral" }.each do |old, now|
      expect { described_class.new("Tag", variant: old) }
        .to raise_error(ArgumentError, "badge: use #{now} instead of variant: #{old.inspect}")
    end
  end

  it "raises on an old name in production too, where a failure would look like an ordinary badge" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    expect { described_class.new("Failed", variant: :danger) }.to raise_error(ArgumentError)
  end

  it "renders a signal from its variant and tone" do
    render_inline(described_class.new("Info", variant: :soft, tone: :info))

    expect(page).to have_css("span.bg-info-surface.text-info")
  end

  it "renders an anchor when href: is given" do
    render_inline(described_class.new("Docs", href: "/docs"))

    expect(page).to have_link("Docs", href: "/docs")
  end

  # Anchors are the one focusable badge path — focus-ring must render there (WCAG 2.4.7);
  # BASE no longer carries it (see the span assertions above), so only the href branch does.
  it "renders a focus-ring on a linked (anchor) badge" do
    render_inline(described_class.new("Docs", href: "/docs"))

    expect(page).to have_css("a.focus-ring.min-h-input")
  end

  # data-variant/data-tone are a stable hook for callers (JS, specs, CSS) to target a
  # cell without parsing the Tailwind class list.
  it "emits data-variant and data-tone attributes" do
    render_inline(described_class.new("Done", variant: :soft, tone: :success))

    expect(page).to have_css("span[data-variant='soft'][data-tone='success']")
  end

  # Fail-loud cell guard: an unproven (variant, tone) cell raises in development/test.
  it "raises on an unknown variant" do
    expect {
      render_inline(described_class.new("X", variant: :bogus))
    }.to raise_error(ArgumentError)
  end

  # There is NO solid-danger badge fill — only the tinted [:soft, :danger] chip is
  # proven. variant: :solid, tone: :danger is an unproven cell and must raise.
  it "raises on the unproven solid-danger cell" do
    expect {
      render_inline(described_class.new("X", variant: :solid, tone: :danger))
    }.to raise_error(ArgumentError)
  end
end
