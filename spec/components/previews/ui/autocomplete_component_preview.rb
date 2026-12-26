# frozen_string_literal: true

module UI
  # # Autocomplete
  #
  # A text field that suggests answers while the person types. Any text can be sent.
  #
  # ## Use when
  # - Any answer is fine and suggestions save typing: a city, a job title, a tag name.
  #
  # ## Don't use when
  # - The answer must come from the list. Use `combobox`.
  # - The list is short. Use `select` or `radio_group`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a real label or an `aria-label`; the APG combobox keys; focus stays
  #   in the field; a status region says how many suggestions there are.
  # - **You supply:** `label:`, and a hint if it isn't clear that any answer is fine.
  #
  # ## Related
  # `combobox` · `select` · `search_input` · `input`
  # @logical_path Forms & Inputs
  class AutocompleteComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # Type a letter or press Down. A city that isn't in the list is fine too.
    def default
    end

    # The form field writes the label, so the field takes its name from `label:` instead.
    def in_a_form_field
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — use it when the answer must come from the list
    #
    # Any text is sent, so "Marz" is as good as "March". Use `combobox`, or `select` for a
    # list this short.
    # @label Don't · an answer that must be in the list
    def dont_use_for_a_fixed_list
    end

    # @!endgroup
  end
end
