# frozen_string_literal: true

module UI
  # # Quote
  #
  # Text that people can quote in a field on the page, all of it or the part they select.
  #
  # ## Use when
  # - People answer something they can read on the same page: a post, a comment, a ticket.
  #
  # ## Don't use when
  # - You show a quote. Use `markdown`, or a `<blockquote>`.
  # - People copy text to take it elsewhere. Use `copy`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a 44px button under the passage does everything the one beside the
  #   selection does; its name says whose text it is; focus goes to the field, below the quote.
  # - **You supply:** a field with a label, and `author:` or `label:` when a page has more
  #   than one passage.
  #
  # ## Related
  # `markdown` · `textarea` · `wysiwyg` · `chat_bubble`
  # @logical_path Forms & Inputs
  class QuoteComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # Select a few words, or press the button to quote it all.
    def default
    end

    # Each passage has its own. They can share a field.
    def several_passages
    end

    # In an editor, it is a real quote block.
    def in_an_editor
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — buttons with the same name
    #
    # Without `author:` or `label:`, a screen reader hears "Quote" twice and can't tell
    # which is which.
    # @label Don't · buttons with the same name
    def dont_repeat_the_name
    end

    # @!endgroup
  end
end
