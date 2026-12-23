# frozen_string_literal: true

module UI
  # # Sparkline
  #
  # A small line showing the shape of a trend. Inline SVG, with no JavaScript.
  #
  # ## Use when
  # - A number needs a hint of how it got there, in a table cell or beside a `stat`.
  #
  # ## Don't use when
  # - People need to read exact values, compare series or see dates. Use `chart`.
  # - You are showing one amount out of a total. Use `meter`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a named image with a `label:`, and hidden from screen readers
  #   without one.
  # - **You supply:** a `label:` that states the trend, unless text beside the line
  #   already does.
  #
  # ## Related
  # `chart` · `stat`
  # @logical_path Data Display
  class SparklineComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # On its own, so the label states the trend.
    def default
    end

    # The text gives the numbers, so the line needs no label.
    def beside_text
    end

    # Size and color come from `class:`.
    def sized_and_colored
    end

    # One value and equal values both draw a flat line.
    def few_values
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a label that says nothing
    #
    # "Sparkline" names the shape on the screen, not what it shows. State the trend.
    # @label Don't · a label that says nothing
    def dont_vague_label
    end

    # @!endgroup
  end
end
