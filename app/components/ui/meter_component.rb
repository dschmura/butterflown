# frozen_string_literal: true

module UI
  # A labeled bar showing an amount within a known range, such as storage used.
  # Usage, options and the accessibility contract: docs/components/meter.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class MeterComponent < ApplicationComponent
    # Forced colors drops both backgrounds, so the track and fill name system colors.
    TRACK = "h-2 w-full overflow-hidden rounded-full forced-colors:border forced-colors:border-[CanvasText]"
    FILL = "h-full forced-colors:bg-[Highlight]"

    # Each tone as [ track, fill ].
    TONES = {
      neutral: [ "bg-interactive/20", "bg-interactive" ],
      info: [ "bg-info/20", "bg-info" ],
      success: [ "bg-success/20", "bg-success" ],
      warning: [ "bg-warning/20", "bg-warning" ],
      danger: [ "bg-danger/20", "bg-danger" ]
    }.freeze

    # value_text: replaces the "72 of 100" readout, and is what a screen reader announces
    # tone:       color only, so say what it means in the label or value_text
    def initialize(value:, label:, min: 0, max: 100, value_text: nil, tone: :neutral, **html_attrs)
      raise ArgumentError, "UI::MeterComponent label: can't be blank" if label.blank?

      check_range(value: value, min: min, max: max)
      @tone = tone.respond_to?(:to_sym) ? tone.to_sym : tone
      raise ArgumentError, "UI::MeterComponent tone: must be one of #{TONES.keys.inspect}" unless TONES.key?(@tone)

      @label = label
      # Rationals, so subtracting and dividing are exact at any size.
      @min, @max = min.to_r, max.to_r
      @value = value.to_r.clamp(@min, @max)
      @value_text = value_text.presence
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
      @id = @html_attrs.delete(:id).presence
      @label_id = "#{@id || "meter-#{SecureRandom.hex(4)}"}-label"
    end

    def call
      content_tag(:div, **merge_html_attrs({ id: @id, class: cn("space-y-1", @extra_class) }, @html_attrs)) do
        concat caption
        concat track
      end
    end

    private

    def check_range(numbers)
      numbers.each do |name, number|
        next if number.is_a?(Numeric) && number.real? && number.finite?

        raise ArgumentError, "UI::MeterComponent #{name}: must be a finite number, got #{number.inspect}"
      end
      raise ArgumentError, "UI::MeterComponent min: must be less than max:" unless numbers[:min] < numbers[:max]
    end

    def caption
      content_tag(:div, class: "flex flex-wrap items-baseline justify-between gap-x-4 text-sm") do
        concat content_tag(:span, @label, id: @label_id, class: "font-medium text-text-heading", data: { slot: "meter-label" })
        concat content_tag(:span, readout, class: "tabular-nums text-text-body", data: { slot: "meter-readout" })
      end
    end

    def readout
      @value_text || I18n.t("modelrails_ui.meter.readout", default: "%{value} of %{max}",
        value: number_with_delimiter(plain(@value)), max: number_with_delimiter(plain(@max)))
    end

    def track
      track_color, fill_color = TONES.fetch(@tone)
      attrs = {
        class: cn(TRACK, track_color),
        role: "meter",
        "aria-labelledby": @label_id,
        "aria-valuenow": plain(@value),
        "aria-valuemin": plain(@min),
        "aria-valuemax": plain(@max)
      }
      attrs[:"aria-valuetext"] = @value_text if @value_text

      content_tag(:div, content_tag(:div, nil, class: cn(FILL, fill_color), style: "width: #{percent}%"), **attrs)
    end

    def percent
      ((@value - @min) / (@max - @min) * 100).to_f.round(2)
    end

    # A whole number or a rounded decimal, never "0.30000000000000004" or "1.0e-05".
    def plain(number)
      rounded = number.round(decimals)
      rounded.denominator == 1 ? rounded.numerator : BigDecimal(rounded, 30).to_s("F")
    end

    # Two places, or more when the range is small enough to need them.
    def decimals
      @decimals ||= (2..).find { |places| (@max - @min) * 10**places >= 1000 }
    end
  end
end
