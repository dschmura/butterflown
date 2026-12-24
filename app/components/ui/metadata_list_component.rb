# frozen_string_literal: true

module UI
  # A list of facts about one thing: each label with its value, in a real `<dl>`.
  # Usage, options and the accessibility contract: docs/components/metadata_list.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class MetadataListComponent < ApplicationComponent
    renders_many :items, ->(label:, **html_attrs) { ItemComponent.new(label: label, layout: @layout, **html_attrs) }

    BASE = "grid gap-x-6 gap-y-4 text-sm"

    COLUMNS = {
      1 => "grid-cols-1",
      2 => "grid-cols-1 sm:grid-cols-2",
      3 => "grid-cols-1 sm:grid-cols-2 lg:grid-cols-3"
    }.freeze

    LAYOUTS = {
      stacked: "space-y-1",
      inline: "flex flex-wrap items-baseline gap-x-2",
      aligned: "flex flex-wrap items-baseline gap-x-3"
    }.freeze

    # columns: 1, 2 or 3 on wide screens; always one on a phone
    # layout:  :stacked (value under its label), :inline (beside it) or :aligned (beside it, lined up)
    def initialize(columns: 1, layout: :stacked, **html_attrs)
      @columns = columns
      @layout = layout.respond_to?(:to_sym) ? layout.to_sym : layout
      raise ArgumentError, "UI::MetadataListComponent columns: must be one of #{COLUMNS.keys.inspect}" unless COLUMNS.key?(@columns)
      raise ArgumentError, "UI::MetadataListComponent layout: must be one of #{LAYOUTS.keys.inspect}" unless LAYOUTS.key?(@layout)

      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      raise ArgumentError, "UI::MetadataListComponent needs at least one item" unless items?

      content_tag(:dl, safe_join(items),
        **merge_html_attrs({ class: cn(BASE, COLUMNS.fetch(@columns), @extra_class) }, @html_attrs))
    end

    class ItemComponent < ApplicationComponent
      include BlockValue

      TERM = "font-medium text-text-muted"
      VALUE = "min-w-0 break-words text-text-heading"

      # The value drops under its label when the list, not the screen, leaves it under 10rem.
      ALIGNED_TERM = "w-32 shrink-0"
      ALIGNED_VALUE = "grow basis-40"

      def initialize(label:, layout: :stacked, **html_attrs)
        raise ArgumentError, "UI::MetadataListComponent item label: can't be blank" if label.blank?

        @label = label
        @layout = layout
        @html_attrs = html_attrs.symbolize_keys
        @extra_class = @html_attrs.delete(:class)
      end

      def call
        content_tag(:div, **merge_html_attrs({ class: cn(LAYOUTS.fetch(@layout), @extra_class) }, @html_attrs)) do
          safe_join([
            content_tag(:dt, @label, class: cn(TERM, (ALIGNED_TERM if aligned?))),
            content_tag(:dd, content.presence || none, class: cn(VALUE, (ALIGNED_VALUE if aligned?)))
          ])
        end
      end

      private

      def aligned? = @layout == :aligned

      def none
        safe_join([
          content_tag(:span, "—", "aria-hidden": "true"),
          content_tag(:span, I18n.t("modelrails_ui.metadata_list.none", default: "None"), class: "sr-only")
        ])
      end
    end
  end
end
