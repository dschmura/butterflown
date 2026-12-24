# frozen_string_literal: true

module UI
  # # Metadata list
  #
  # A list of facts about one thing: each label with its value, in a real `<dl>`.
  #
  # ## Use when
  # - A detail page shows a handful of facts about one record.
  #
  # ## Don't use when
  # - You are comparing the same facts across several records. Use `table`.
  # - The rows are links or have no labels. Use `list_group`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a real `<dl>`; an empty value shows a dash that reads as "None".
  # - **You supply:** short labels, and a heading above the list if the page needs one.
  #
  # ## Related
  # `data_table` · `list_group` · `stat`
  # @logical_path Data Display
  class MetadataListComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # One column, with each value under its label. The last value is empty.
    def default
    end

    # Each value beside its label.
    def inline
    end

    # Every value starts at the same place, or under its label when the list is narrow.
    def aligned
    end

    # Three columns on a wide screen, one on a phone.
    def columns
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — several records in one list
    #
    # Readers can't compare the two projects, because nothing lines them up. Use a
    # `table`.
    # @label Don't · several records in one list
    def dont_comparison
    end

    # @!endgroup
  end
end
