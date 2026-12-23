# frozen_string_literal: true

module UI
  # # Fieldset
  #
  # A group of fields with a visible name, as a native `<fieldset>` and `<legend>`.
  #
  # ## Use when
  # - Several fields answer one question together: an address, a card, a date range.
  #
  # ## Don't use when
  # - You only need space between fields. Use `field_group`.
  # - `radio_group` or the form builder's collection helpers already name the group.
  #
  # ## Accessibility contract
  # - **Guarantees:** a real legend; the hint and error linked by `aria-describedby`,
  #   error first; native `disabled`, which reaches every native form control inside.
  # - **You supply:** a short legend, and an `id:` when two on a page share a legend.
  #   Turn off rich-text editors and links in a disabled fieldset yourself.
  #
  # ## Related
  # `form_field` · `radio_group` · `separator`
  # @logical_path Forms & Inputs
  class FieldsetComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # A legend and a hint over two fields.
    def default
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a fieldset around one field
    #
    # The legend repeats the label, so a screen reader says "Email" twice. One field
    # needs `form_field` alone.
    # @label Don't · one field
    def dont_wrap_one_field
    end

    # @!endgroup
  end
end
