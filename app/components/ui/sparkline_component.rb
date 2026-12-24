# frozen_string_literal: true

module UI
  # A small line showing the shape of a trend, drawn as inline SVG in the text color.
  # Usage, options and the accessibility contract: docs/components/sparkline.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class SparklineComponent < ApplicationComponent
    WIDTH = 100
    HEIGHT = 24
    # Room for half the stroke, so a peak at the edge isn't cut off.
    PAD = 2

    def initialize(values:, label: nil, **html_attrs)
      @values = check(values)
      @label = label.presence
      html_attrs = aria_from_label(html_attrs)
      @html_attrs = html_attrs
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      content_tag(:svg, line, **svg_attrs)
    end

    private

    # Rationals, because subtracting very large floats overflows to Infinity.
    def check(values)
      unless values.is_a?(Enumerable) && values.all? { |value| value.is_a?(Numeric) && value.real? && value.finite? }
        raise ArgumentError, "UI::SparklineComponent values: must be a list of finite numbers, got #{values.inspect}"
      end

      values.map(&:to_r)
    end

    # label: alone decides whether this is a named image or hidden, however aria is spelled.
    def aria_from_label(html_attrs)
      attrs = html_attrs.symbolize_keys
      (attrs.delete(:aria) || {}).each { |key, value| attrs[:"aria-#{key.to_s.dasherize}"] = value }
      if attrs.values_at(:"aria-label", :"aria-labelledby").any?
        raise ArgumentError, "UI::SparklineComponent takes its name from label: and not from an aria attribute"
      end

      attrs.except(:role, :"aria-hidden", :"aria-label", :"aria-labelledby")
    end

    # svg opts out of forced colors by default, so a caller's dark color could vanish on black.
    def svg_attrs
      attrs = merge_html_attrs({
        class: cn("inline-block h-6 w-24 forced-color-adjust-auto", @extra_class),
        viewBox: "0 0 #{WIDTH} #{HEIGHT}",
        preserveAspectRatio: "none"
      }, @html_attrs)
      attrs.merge(@label ? { role: "img", "aria-label": @label } : { "aria-hidden": "true" })
    end

    def line
      return if @values.empty?

      content_tag(:polyline, nil, points: points.map { |point| point.join(",") }.join(" "),
        fill: "none", stroke: "currentColor", "stroke-width": "2",
        "stroke-linecap": "round", "stroke-linejoin": "round", "vector-effect": "non-scaling-stroke")
    end

    def points
      middle = HEIGHT / 2.0
      return [ [ 40.0, middle ], [ 60.0, middle ] ] if @values.one?

      low, high = @values.minmax
      @values.each_with_index.map do |value, index|
        height = low == high ? 0.5 : (value - low) / (high - low)
        [ place(index.to_r / (@values.size - 1), WIDTH), place(1 - height, HEIGHT) ]
      end
    end

    # A share from 0 to 1 as a position inside the padded box.
    def place(share, size)
      (PAD + share * (size - 2 * PAD)).to_f.round(2)
    end
  end
end
