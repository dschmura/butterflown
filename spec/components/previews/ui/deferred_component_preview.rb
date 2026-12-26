# frozen_string_literal: true

module UI
  # # Deferred
  #
  # A part of a page that loads after the rest, in a Turbo Frame.
  #
  # ## Use when
  # - One part of a page is slow, and the rest is useful without it.
  #
  # ## Don't use when
  # - It is what people came for. Render it with the page.
  # - You are waiting for a task to finish. Use `progress` or `spinner`.
  #
  # ## Accessibility contract
  # - **Guarantees:** loading is said once; a failure is said at once and can be tried
  #   again from the keyboard.
  # - **You supply:** a heading outside it, and a placeholder about as big as what
  #   arrives.
  #
  # ## Related
  # `skeleton` · `spinner` · `progress`
  # @logical_path Feedback & Status
  class DeferredComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # The heading is there at once. The number arrives after it.
    def default
    end

    # A placeholder in the shape of what arrives keeps the page from jumping.
    def own_placeholder
    end

    # The page at the address doesn't have this part, so a message and "Try again" take the
    # placeholder's place.
    def cant_load
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — what people came for
    #
    # The order is why someone opened this page. Making them wait for it, and hiding it
    # from anyone it fails to load for, helps nobody. Render it with the page.
    # @label Don't · what people came for
    def dont_main_content
    end

    # @!endgroup
  end
end
