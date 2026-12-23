# frozen_string_literal: true

module UI
  # One headline number with its label, and optionally how it changed.
  # Usage, options and the accessibility contract: docs/components/stat.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class StatComponent < ApplicationComponent
    include BlockValue

    LABEL = "text-sm font-medium text-text-muted"
    VALUE = "text-3xl font-semibold tabular-nums text-text-heading"
    DELTA = "inline-flex items-center gap-1 text-sm font-medium"
    HINT = "text-sm text-text-muted"

    SENTIMENTS = {
      neutral: "text-text-muted",
      positive: "text-success",
      negative: "text-danger"
    }.freeze

    ARROWS = {
      up: "M12 19V5M5 12l7-7 7 7",
      down: "M12 5v14M5 12l7 7 7-7",
      flat: "M5 12h14"
    }.freeze

    # A check in a circle and a warning triangle, so good and bad differ by shape too.
    SENTIMENT_ICONS = {
      positive: "M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0ZM8 12l3 3 5-6",
      negative: "M12 3 2 21h20L12 3ZM12 10v5M12 18v.01"
    }.freeze

    # direction: nil, :up, :down or :flat; written before the delta as a word
    # sentiment: :neutral, :positive or :negative; colors the delta and adds an icon and a hidden word
    def initialize(label:, delta: nil, direction: nil, sentiment: :neutral, hint: nil, **html_attrs)
      raise ArgumentError, "UI::StatComponent label: can't be blank" if label.blank?

      @label = label
      @delta = delta
      @direction = direction.respond_to?(:to_sym) ? direction.to_sym : direction
      @sentiment = sentiment.respond_to?(:to_sym) ? sentiment.to_sym : sentiment
      check_options
      @hint = hint
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      raise ArgumentError, "UI::StatComponent needs a value: pass it as a block" if content.blank?

      content_tag(:div, **merge_html_attrs({ class: cn("space-y-1", @extra_class) }, @html_attrs)) do
        concat content_tag(:p, @label, class: LABEL, data: { slot: "stat-label" })
        concat content_tag(:div, content, class: VALUE, data: { slot: "stat-value" })
        concat delta_line if @delta.present?
        concat content_tag(:p, @hint, class: HINT, data: { slot: "stat-hint" }) if @hint.present?
      end
    end

    private

    def check_options
      unless @direction.nil? || ARROWS.key?(@direction)
        raise ArgumentError, "UI::StatComponent direction: must be nil or one of #{ARROWS.keys.inspect}"
      end
      unless SENTIMENTS.key?(@sentiment)
        raise ArgumentError, "UI::StatComponent sentiment: must be one of #{SENTIMENTS.keys.inspect}"
      end
      return if @delta.present?

      raise ArgumentError, "UI::StatComponent direction: needs a delta: to describe" if @direction
      raise ArgumentError, "UI::StatComponent sentiment: needs a delta: to describe" unless @sentiment == :neutral
    end

    def delta_line
      parts = [ arrow, delta_text, sentiment_icon, sentiment_text ].compact
      content_tag(:p, safe_join(parts), class: cn(DELTA, SENTIMENTS.fetch(@sentiment)), data: { slot: "stat-delta" })
    end

    def delta_text
      case @direction
      when :up then I18n.t("modelrails_ui.stat.up", delta: @delta, default: "Up %{delta}")
      when :down then I18n.t("modelrails_ui.stat.down", delta: @delta, default: "Down %{delta}")
      when :flat then I18n.t("modelrails_ui.stat.flat", delta: @delta, default: "Flat, %{delta}")
      else @delta
      end
    end

    def sentiment_text
      word = case @sentiment
      when :positive then I18n.t("modelrails_ui.stat.good", default: "good")
      when :negative then I18n.t("modelrails_ui.stat.bad", default: "bad")
      end
      content_tag(:span, " #{word}", class: "sr-only") if word
    end

    def arrow
      icon(ARROWS.fetch(@direction)) if @direction
    end

    def sentiment_icon
      icon(SENTIMENT_ICONS.fetch(@sentiment), data: { slot: "stat-sentiment" }) if SENTIMENT_ICONS.key?(@sentiment)
    end

    def icon(path, **attrs)
      content_tag(:svg,
        content_tag(:path, nil, d: path, "stroke-linecap": "round", "stroke-linejoin": "round"),
        class: "size-4 shrink-0", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
        "stroke-width": "2", "aria-hidden": "true", **attrs)
    end
  end
end
