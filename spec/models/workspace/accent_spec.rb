require "rails_helper"

RSpec.describe Workspace::Accent do
  def srgb(oklch)
    described_class.linear_srgb(oklch).map do |channel|
      encoded = channel <= 0.0031308 ? 12.92 * channel : (1.055 * (channel**(1 / 2.4))) - 0.055
      (encoded * 255).round
    end
  end

  it "converts OKLCH as the CSS Color 4 reference does" do
    expect(srgb([ 0.627955, 0.257683, 29.2339 ])).to eq([ 255, 0, 0 ])
    expect(srgb([ 0.519752, 0.176858, 142.495 ])).to eq([ 0, 128, 0 ])
    expect(described_class.contrast([ 0, 0, 0 ], [ 1, 0, 0 ])).to be_within(0.01).of(21)
  end

  it "gives every hue a light and a dark shade, in gamut, that reads at AAA 7:1 wherever it is used" do
    failures = (0...360).flat_map do |hue|
      accent = described_class.new(hue)
      [ [ accent.light, accent.light_contrasts(accent.light) ], [ accent.dark, accent.dark_contrasts(accent.dark) ] ]
        .reject { |color, contrasts| described_class.in_gamut?(color) && contrasts.min >= 7 }
        .map { |color, contrasts| [ hue, color, contrasts.min.round(2) ] }
    end

    expect(failures).to eq([])
  end

  it "measures against the surfaces _brand.css actually paints" do
    brand = Rails.root.join("app/assets/tailwind/tokens/_brand.css").read
    literal = ->(oklch) { "oklch(#{oklch.join(" ")})" }

    expect(brand).to include("--neutral-50:  #{literal.(described_class::PAPER)}")
    expect(brand).to include("--color-surface:         #{literal.(described_class::DARK_PAGE)}")
    expect(brand).to include("--color-surface-raised:  #{literal.(described_class::DARK_CARD)}")
    expect(brand).to include("--color-surface-sunken:  #{literal.(described_class::DARK_SUNKEN)}")
  end

  it "tints what is selected in the dark as application.css does, lighter than the page and its cards" do
    css = Rails.root.join("app/assets/tailwind/application.css").read
    tints = (0...360).map { |hue| described_class.new(hue).then { |accent| accent.dark_tint(accent.dark) } }

    expect(css).to include("color-mix(in oklch, var(--ws-primary-dark) 15%, oklch(#{described_class::DARK_PAGE.first} 0 none))")
    expect(tints.map(&:first)).to all(be > described_class::DARK_CARD.first)
    expect(described_class::DARK_SUNKEN.first).to be > described_class::DARK_CARD.first
  end

  it "keeps the focus ring, which is the accent, at 3:1 or more on every surface in both themes" do
    rings = (0...360).flat_map do |hue|
      accent = described_class.new(hue)
      [ [ accent.light, [ described_class::PAPER, described_class::WHITE ] ],
        [ accent.dark, [ described_class::DARK_PAGE, described_class::DARK_CARD, described_class::DARK_SUNKEN ] ] ]
        .flat_map { |ring, grounds| grounds.map { |ground| described_class.contrast(ring, ground) } }
    end

    expect(rings.min).to be >= 3
  end

  it "darkens the hues a fixed lightness would leave under AAA" do
    fixed = described_class.allocate.light_contrasts([ 0.40, 0.15, 160 ]).min
    accent = described_class.new(160)

    expect(fixed).to be < 7
    expect(accent.light_contrasts(accent.light).min).to be >= 7
  end

  it "writes both shades as the custom properties the branded cascade reads" do
    expect(described_class.for(210).style).to match(/\A--ws-primary-light: oklch\([\d.]+ [\d.]+ 210\); --ws-primary-dark: oklch\([\d.]+ [\d.]+ 210\);\z/)
  end

  it "takes any integer hue, wrapping past 360" do
    expect(described_class.for(570).style).to eq(described_class.for(210).style)
  end
end
