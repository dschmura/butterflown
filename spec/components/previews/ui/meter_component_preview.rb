# frozen_string_literal: true

module UI
  # # Meter
  #
  # A labeled bar showing an amount within a known range, such as storage used.
  #
  # ## Use when
  # - You are showing how much of a known total is used, filled or scored.
  #
  # ## Don't use when
  # - A task is moving to completion. Use `progress`.
  # - There is no maximum. Use `stat`.
  #
  # ## Accessibility contract
  # - **Guarantees:** `role="meter"` named by its visible label; the amount is always
  #   written out.
  # - **You supply:** a label that says what is measured, and words for what the tone
  #   means.
  #
  # ## Related
  # `progress` · `stat`
  # @logical_path Feedback & Status
  class MeterComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # The amount and its maximum are written out.
    def default
    end

    # `value_text:` writes the amount your way. Screen readers hear it too.
    def with_value_text
    end

    # Every tone. Each one says what it means in words.
    def tones
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a task in a meter
    #
    # An upload is a task that finishes, so it needs `progress`.
    # @label Don't · a task in a meter
    def dont_task
    end

    # @!endgroup
  end
end
