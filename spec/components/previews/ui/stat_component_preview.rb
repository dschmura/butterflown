# frozen_string_literal: true

module UI
  # # Stat
  #
  # One headline number with its label, and optionally how it changed.
  #
  # ## Use when
  # - A dashboard or summary page leads with a few key numbers.
  #
  # ## Don't use when
  # - You have several ordinary facts about one record. Use `metadata_list`.
  # - The number is part of a known total. Use `meter`.
  #
  # ## Accessibility contract
  # - **Guarantees:** the direction is a visible word, not only an arrow; good and bad
  #   differ by icon and hidden word, not only color; no heading element.
  # - **You supply:** a label that makes sense on its own.
  #
  # ## Related
  # `metadata_list` · `meter` · `sparkline`
  # @logical_path Data Display
  class StatComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # A number and its label.
    def default
    end

    # A change, in words, with icons and a color. Screen readers hear "Up 12% good".
    def with_change
    end

    # Up can be bad. Direction and sentiment are separate.
    def rising_costs
    end

    # Little or no change.
    def flat
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a sign and a direction
    #
    # This reads "Down -12%", which says it twice. Pass the size of the change only.
    # @label Don't · a sign and a direction
    def dont_sign_and_direction
    end

    # @!endgroup
  end
end
