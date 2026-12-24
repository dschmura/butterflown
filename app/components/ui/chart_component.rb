# frozen_string_literal: true

module UI
  # A data-visualization wrapper — renders a `<canvas>` wired to `chart_controller.js` (a thin adapter for Chart.js).
  # Usage, options and the accessibility contract: docs/components/chart.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class ChartComponent < ApplicationComponent
    TYPES = %w[bar line pie doughnut radar polarArea].freeze

    WRAPPER_CLS = "relative flex flex-col gap-1"
    # Chart.js sizes the canvas to its parent, so the legend can't share one with it. In a
    # fixed height the drawing keeps three fifths, and a longer legend scrolls.
    CANVAS_CLS = "relative min-h-3/5 w-full min-w-0 flex-1"

    LEGEND_CLS = "flex flex-wrap justify-center gap-x-2 overflow-y-auto"
    ENTRY_CLS  = "group inline-flex min-h-input items-center gap-2 rounded-md px-2 text-sm text-text-body " \
                 "hover:bg-surface-sunken focus-ring focus-visible:-outline-offset-2"
    # In high contrast mode the swatch keeps the colour the drawing has.
    SWATCH_CLS = "size-3 shrink-0 rounded-xs border border-border-strong forced-color-adjust-none " \
                 "group-aria-[pressed=false]:invisible"
    NAME_CLS   = "group-aria-[pressed=false]:line-through"

    # These draw an entry for each label. The other types draw one for each dataset.
    PER_LABEL = %w[pie doughnut polarArea].freeze

    # AAA-tuned OKLCH series palette. Same recipe as the `bg-hue-*` design tokens
    # (L=0.35, C=0.20 — clears 7:1 against white text and ≥3:1 against the page
    # surface) spread across distinct hues. Chart.js draws to a bitmap and can't
    # consume CSS classes, so we hand it concrete OKLCH strings — semantic values,
    # never raw hex. Callers override per-dataset via `background_color:`.
    DEFAULT_SERIES = [
      "oklch(0.35 0.20 264)", # blue
      "oklch(0.35 0.20 150)", # green
      "oklch(0.35 0.20 25)",  # red
      "oklch(0.35 0.20 300)", # purple
      "oklch(0.35 0.20 60)",  # amber
      "oklch(0.35 0.20 200)"  # teal
    ].freeze

    def initialize(type: :bar, label: nil, labels: [], datasets: [], options: {}, **html_attrs)
      unless TYPES.include?(type.to_s)
        raise ArgumentError,
          "Unknown chart type: #{type.inspect}. Allowed: #{TYPES.join(", ")}"
      end

      @type = type.to_s
      @label = label
      @labels = labels
      @datasets = datasets
      @chart_options = options || {}
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
      @table_id = "chart-data-#{object_id}"
    end

    def call
      drawing = [ legend, content_tag(:div, canvas_tag, class: CANVAS_CLS) ]
      drawing.reverse! if legend_position == "bottom"

      content_tag(:div, class: cn(WRAPPER_CLS, @extra_class), data: { slot: "chart" }) do
        safe_join([ *drawing, data_table ])
      end
    end

    private

    # Hidden until chart_controller.js has a drawing for the buttons to change.
    def legend
      return unless buttons_for_legend?

      names = PER_LABEL.include?(@type) ? @labels : @datasets.map { |d| d[:label] || d["label"] }
      content_tag(:div, class: LEGEND_CLS, role: "group", "aria-label": aria_label, hidden: true,
        data: { slot: "chart-legend", position: legend_position }) do
        safe_join(names.each_with_index.filter_map { |name, i| legend_entry(name, i) if name.present? })
      end
    end

    def legend_entry(name, index)
      content_tag(:button, type: "button", class: ENTRY_CLS, "aria-pressed": "true", data: { index: index }) do
        safe_join([ content_tag(:span, "", class: SWATCH_CLS, "aria-hidden": "true"), content_tag(:span, name, class: NAME_CLS) ])
      end
    end

    # What the buttons can't do is left to the legend Chart.js draws, with everything it was given.
    def buttons_for_legend?
      legend_options && legend_options["display"] != false && %w[top bottom].include?(legend_position) &&
        (legend_options.keys - %w[display position]).empty?
    end

    def legend_position = legend_options&.fetch("position", nil) || "top"

    # nil for no legend: Chart.js takes `false` for it, or for all plugins.
    def legend_options
      plugins = @chart_options.as_json["plugins"]
      return if plugins == false || (plugins && plugins["legend"] == false)

      legend = plugins && plugins["legend"]
      legend.is_a?(Hash) ? legend : {}
    end

    # The canvas is a single labelled graphic. Caller html_attrs merge FIRST, then
    # the a11y attributes apply as overrides so a caller can't strip role / name /
    # the table description (mirrors the rating component's contract).
    def canvas_tag
      attrs = {}
      @html_attrs.each { |k, v| attrs[k.to_s] = v }
      attrs["data"] = {
        controller: "chart",
        chart_type_value: @type,
        chart_config_value: config_json
      }
      attrs["role"] = "img"
      attrs["aria-label"] = aria_label
      attrs["aria-describedby"] = @table_id
      tag.canvas(**attrs)
    end

    def aria_label
      @label.presence || I18n.t("modelrails_ui.chart.label", default: "Chart")
    end

    # The textual equivalent: a real <table> the bitmap can't be. Visually hidden
    # (.sr-only) but in the a11y tree, referenced by the canvas' aria-describedby.
    def data_table
      table = content_tag(:table, safe_join([ content_tag(:caption, aria_label), table_head, table_body ]), id: @table_id)
      content_tag(:div, table, class: "sr-only")
    end

    def table_head
      headers = [ content_tag(:th, "", scope: "col") ] +
        @datasets.map { |d| content_tag(:th, d[:label].to_s, scope: "col") }
      content_tag(:thead, content_tag(:tr, safe_join(headers)))
    end

    def table_body
      rows = @labels.each_with_index.map do |label, row|
        cells = [ content_tag(:th, label.to_s, scope: "row") ] +
          @datasets.map { |d| content_tag(:td, Array(d[:data])[row].to_s) }
        content_tag(:tr, safe_join(cells))
      end
      content_tag(:tbody, safe_join(rows))
    end

    def config_json
      ds = @datasets.each_with_index.map do |d, i|
        camelize_keys(with_default_color(d, i)).compact
      end
      { labels: @labels, datasets: ds, options: @chart_options }.to_json
    end

    # Assign an AAA-tuned palette color when the caller didn't specify one, so a
    # chart is never drawn with an off-system raw color by default.
    def with_default_color(dataset, index)
      return dataset if dataset.key?(:background_color) || dataset.key?(:backgroundColor)

      dataset.merge(background_color: DEFAULT_SERIES[index % DEFAULT_SERIES.size])
    end

    def camelize_keys(hash)
      hash.transform_keys { |k| k.to_s.camelize(:lower) }
    end
  end
end
