# frozen_string_literal: true

module UI
  # # Field group
  #
  # Even space between the fields, fieldsets and separators of a form.
  #
  # ## Use when
  # - You are stacking two or more fields, in a form or inside a `fieldset`.
  #
  # ## Don't use when
  # - The fields need a shared name. Use `fieldset`, with a `field_group` inside it.
  #
  # ## Accessibility contract
  # - **Guarantees:** a plain `<div>` with no role and no name.
  # - **You supply:** a `fieldset` when the grouping has a meaning people need to hear.
  #
  # ## Related
  # `fieldset` · `form_field` · `separator` · `form_builder`
  # @logical_path Forms & Inputs
  class FieldGroupComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # Two fields and a button. The button keeps its own width.
    def default
    end

    # Fields, a separator and a fieldset, all the same distance apart.
    def mixed
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a heading as the group's name
    #
    # The text looks like a name for the two fields, but nothing links it to them. A
    # screen reader says "Street" with no address. Use `fieldset`.
    # @label Don't · unnamed group
    def dont_name_with_text
    end

    # @!endgroup
  end
end
