# frozen_string_literal: true

module UI
  # # Input group
  #
  # One control with text, an icon or a button attached, drawn as a single field.
  #
  # ## Use when
  # - The value has a fixed unit, currency or prefix.
  # - One button acts on this field alone.
  #
  # ## Don't use when
  # - The text is a sentence of help. Use the `hint:` on `form_field`.
  # - You want people to copy a value (`copy`) or search (`search_input`).
  #
  # ## Accessibility contract
  # - **Guarantees:** the text linked by `aria-describedby` when you spread
  #   `g.input_attrs`; one focus outline, on the group; an error border that gets
  #   thicker, not only red; a control at least 44px tall.
  # - **You supply:** a label, and `**g.input_attrs(**f.input_attrs)` on the control.
  #
  # ## Related
  # `form_field` · `input` · `number_input` · `select` · `copy` · `search_input`
  # @logical_path Forms & Inputs
  class InputGroupComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # A currency sign and code, both read with the field.
    def default
    end

    # A decorative icon before a select.
    def with_icon
    end

    # A button after the control. It shows its own focus outline.
    def with_button
    end

    # The field's error reaches the group and the control.
    def with_error
    end

    # The border and control fade. The added text stays easy to read.
    def disabled
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — text that is not linked
    #
    # Without `g.input_attrs`, a screen reader says "Weight" and never says "kg".
    # @label Don't · unlinked text
    def dont_skip_input_attrs
    end

    # @!endgroup
  end
end
