# frozen_string_literal: true

module UI
  # A native `<fieldset>` with a visible legend, for fields that answer one question together.
  # Usage, options and the accessibility contract: docs/components/fieldset.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class FieldsetComponent < ApplicationComponent
    # The data-slot rhythm form_field uses. `min-w-0` undoes the browser's min-content width.
    BASE = "min-w-0 " \
           "[&>[data-slot=legend]+[data-slot=description]]:mt-1 " \
           "[&>[data-slot=description]+[data-slot=description]]:mt-1 " \
           "[&>[data-slot]+[data-slot=control]]:mt-3"

    # `label` matches a field's label, for a group that reads as one more field.
    LEGEND_SIZES = {
      default: "text-base font-semibold text-text-heading",
      label: "text-sm font-medium text-text-body"
    }.freeze

    HINT_CLASSES = "text-sm text-text-muted"
    ERROR_CLASSES = "text-sm text-danger"

    def initialize(legend:, legend_size: :default, hint: nil, error: nil, disabled: false, **html_attrs)
      raise ArgumentError, "UI::FieldsetComponent: legend: can't be blank. It names the group." if legend.blank?

      @legend = legend
      @legend_class = legend_class(legend_size)
      @hint = hint
      @error = error
      @disabled = disabled
      @base_id = html_attrs[:id].presence || "fieldset_#{slug(legend)}"
      @caller_describedby = html_attrs.delete(:"aria-describedby") || html_attrs.delete("aria-describedby")
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      content_tag(:fieldset, **fieldset_attrs) do
        safe_join([
          content_tag(:legend, @legend, class: @legend_class, data: { slot: "legend" }),
          description(@hint, id: hint_id, class: HINT_CLASSES),
          description(@error, id: error_id, class: ERROR_CLASSES),
          content_tag(:div, content, data: { slot: "control" })
        ].compact)
      end
    end

    private

    def fieldset_attrs
      merge_html_attrs({
        class: cn(BASE, @extra_class),
        disabled: @disabled,
        "aria-describedby": describedby,
        data: { slot: "fieldset" }
      }, @html_attrs)
    end

    # Error first, as in form_field.
    def describedby
      [ (error_id if @error.present?), (hint_id if @hint.present?), @caller_describedby ].compact.join(" ").presence
    end

    def hint_id = "#{@base_id}-hint"

    def error_id = "#{@base_id}-error"

    def description(text, **attrs)
      content_tag(:p, text, **attrs, data: { slot: "description" }) if text.present?
    end

    # The same legend gives the same id on every render, so a page morph matches it.
    def slug(legend)
      legend.to_s.downcase.gsub(/[^[:alnum:]]+/, "_").gsub(/\A_+|_+\z/, "")
    end

    def legend_class(size)
      LEGEND_SIZES.fetch(size.to_sym) do
        raise ArgumentError,
          "UI::FieldsetComponent: unknown legend_size #{size.inspect}. Expected one of: #{LEGEND_SIZES.keys.join(", ")}."
      end
    end
  end
end
