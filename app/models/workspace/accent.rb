class Workspace < ApplicationRecord
  # A community's accent from its hue: the OKLCH shade, per theme, that still reads at AAA 7:1 wherever it is
  # used, computed because hues differ in perceived lightness. See /docs/developer/screens.
  class Accent
    FLOOR = 7.2
    LIGHT_CHROMA = 0.15
    DARK_CHROMA = 0.10

    # The page, card and sunken surfaces, as _brand.css resolves them in each theme, and the dark on-interactive text.
    PAPER = [ 0.977, 0.007, 80.7 ].freeze
    DARK_PAGE = [ 0.229, 0.007, 67.4 ].freeze
    DARK_CARD = [ 0.276, 0.009, 67.4 ].freeze
    DARK_SUNKEN = [ 0.31, 0.010, 67.4 ].freeze
    STONE_900 = [ 0.216, 0.006, 56.043 ].freeze
    WHITE = [ 1.0, 0.0, 0.0 ].freeze

    def self.for(hue) = (@cache ||= {})[hue.to_i % 360] ||= new(hue.to_i % 360)

    attr_reader :light, :dark

    def initialize(hue)
      @light = search(hue, chroma: LIGHT_CHROMA, from: 0.60, to: 0.0) { |color| light_contrasts(color) }
      @dark = search(hue, chroma: DARK_CHROMA, from: 0.55, to: 1.0) { |color| dark_contrasts(color) }
    end

    def style = "--ws-primary-light: #{css(light)}; --ws-primary-dark: #{css(dark)};"

    # As text on the page and on a card, as the fill under white text, and on its own subtle tint.
    def light_contrasts(color)
      [ PAPER, WHITE, mix(color, WHITE, 0.10) ].map { |ground| self.class.contrast(color, ground) }
    end

    # As text on the page, a card and a sunken part, as the fill under stone-900 text, and on its own subtle tint.
    def dark_contrasts(color)
      [ DARK_PAGE, DARK_CARD, DARK_SUNKEN, STONE_900, dark_tint(color) ].map { |ground| self.class.contrast(color, ground) }
    end

    # Mixed from the page's lightness, not black, so what is selected stands out from the page and from a card.
    def dark_tint(color) = mix(color, [ DARK_PAGE.first, 0.0, 0.0 ], 0.15)

    def self.contrast(one, other)
      lighter, darker = [ luminance(one), luminance(other) ].minmax.reverse
      (lighter + 0.05) / (darker + 0.05)
    end

    def self.luminance(oklch)
      linear = linear_srgb(oklch).map { |channel| channel.clamp(0.0, 1.0) }
      (0.2126 * linear[0]) + (0.7152 * linear[1]) + (0.0722 * linear[2])
    end

    def self.in_gamut?(oklch) = linear_srgb(oklch).all? { |channel| channel.between?(-0.0001, 1.0001) }

    # Björn Ottosson's OKLab to linear sRGB.
    def self.linear_srgb((l, c, h))
      a = c * Math.cos(h * Math::PI / 180)
      b = c * Math.sin(h * Math::PI / 180)
      lms = [ l + (0.3963377774 * a) + (0.2158037573 * b), l - (0.1055613458 * a) - (0.0638541728 * b), l - (0.0894841775 * a) - (1.2914855480 * b) ].map { it**3 }
      [ (4.0767416621 * lms[0]) - (3.3077115913 * lms[1]) + (0.2309699292 * lms[2]),
        (-1.2684380046 * lms[0]) + (2.6097574011 * lms[1]) - (0.3413193965 * lms[2]),
        (-0.0041960863 * lms[0]) - (0.7034186147 * lms[1]) + (1.7076147010 * lms[2]) ]
    end

    private

    # Steps from `from` toward `to` until the shade clears the floor everywhere, lowering chroma to stay in gamut.
    def search(hue, chroma:, from:, to:)
      step = from > to ? -0.005 : 0.005
      from.step(to, step).each do |lightness|
        color = [ lightness.round(3), gamut_chroma(lightness, chroma, hue), hue ]
        return color if yield(color).min >= FLOOR
      end
      raise ArgumentError, "no AAA accent for hue #{hue}"
    end

    def gamut_chroma(lightness, chroma, hue)
      chroma.step(0, -0.005).find { |c| self.class.in_gamut?([ lightness, c, hue ]) }.to_f.round(3)
    end

    # color-mix(in oklch, color share%, other): lightness and chroma blend; an achromatic other takes color's hue.
    def mix((l, c, h), (other_l, other_c, _), share)
      [ (l * share) + (other_l * (1 - share)), (c * share) + (other_c * (1 - share)), h ]
    end

    def css((l, c, h)) = "oklch(#{l} #{c} #{h})"
  end
end
