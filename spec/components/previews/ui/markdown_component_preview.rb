# frozen_string_literal: true

module UI
  # # Markdown
  #
  # Text that people typed, also people you don't know, shown safely.
  #
  # ## Use when
  # - People type more than one line and you show it to others: a comment, a description.
  #
  # ## Don't use when
  # - Your own team writes the text with HTML in it. The tags would show as text.
  # - People write in an editor with buttons. That is Action Text.
  #
  # ## Accessibility contract
  # - **Guarantees:** real elements at 7:1, heading levels that never skip one, tables and
  #   code that a keyboard can scroll, and the reading direction of the text's own language.
  # - **You supply:** a heading or a label near it that says what the text is, and the
  #   `level:` that fits below it.
  #
  # ## Related
  # `code_block` · `chat_bubble`
  # @logical_path Data Display
  class MarkdownComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # A comment someone typed.
    def default
    end

    # Formatting needs the CommonMarker gem. Without it, the same text shows as it was typed.
    def everything_that_comes_out
    end

    # Scripts, images and links that could do harm leave only their text.
    def text_from_a_stranger
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — your own HTML
    #
    # The tags show as text. For text your team writes with HTML, use a view or Rails' `sanitize`.
    # @label Don't · your own HTML
    def dont_your_own_html
    end

    # @!endgroup
  end
end
