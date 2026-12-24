# frozen_string_literal: true

module UI
  # Even spacing between the fields, fieldsets and separators of a form.
  # Usage, options and the accessibility contract: docs/components/field_group.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class FieldGroupComponent < ApplicationComponent
    # Margins, not a flex gap: a flex column would stretch a submit button to full width.
    # A leading hidden input adds no space.
    SPACING = "[&>:where(:not([type=hidden]))~*]:mt-6"

    # The form builder's checkbox leaves its hint and error loose beside its row.
    DESCRIPTIONS = "[&>*+[data-slot=description]]:mt-2 " \
                   "[&>[data-slot=description]+[data-slot=description]]:mt-1"

    def initialize(**html_attrs)
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      own = { class: cn(SPACING, DESCRIPTIONS, @extra_class), data: { slot: "field-group" } }
      content_tag(:div, content, **merge_html_attrs(own, @html_attrs))
    end
  end
end
