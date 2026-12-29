# frozen_string_literal: true

module UI
  # # Code block
  #
  # Some code, shown as it was written, that people can read, scroll and copy.
  #
  # ## Use when
  # - People read, compare or copy code, a command, a configuration file or some output.
  #
  # ## Don't use when
  # - It is one word inside a sentence. Write a `<code>` tag.
  # - It is one value to copy, such as a link or a token. Use `copy`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a name, a Tab stop with `focus-ring`, arrow keys that scroll a
  #   long line, and a Copy button that announces what it did.
  # - **You supply:** a `title:` when a page has several blocks in the same language.
  #
  # ## Related
  # `copy` · `kbd` · `textarea`
  # @logical_path Data Display
  class CodeBlockComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # The language is shown above the code. Colors need the Rouge gem.
    def default
    end

    # The title takes the language's place. Tab to the code and press Right to read the rest.
    def titled_with_a_long_line
    end

    # The plus and minus signs say what changed, not only the colors.
    def diff
    end

    # No language, no title and no button.
    def plain_output
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — one value to copy
    #
    # A link or a token is one value, not code. `copy` shows it with a label that says what it is.
    # @label Don't · one value to copy
    def dont_one_value
    end

    # @!endgroup
  end
end
