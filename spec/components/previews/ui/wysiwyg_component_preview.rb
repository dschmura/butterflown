# frozen_string_literal: true

module UI
  # # Wysiwyg
  #
  # A rich-text field that sends HTML with its form. It works with **Trix**, which comes
  # with Action Text, and **Lexxy**. This app loads Lexxy, so Trix's examples here take no text.
  #
  # ## Use when
  # - People write text with bold, links or lists in it.
  #
  # ## Don't use when
  # - Plain text is enough: use `textarea`.
  # - People add files: use Rails' own `rich_text_area`, which knows where to upload them.
  #
  # ## Accessibility contract
  # - **Guarantees (Trix):** a toolbar that works with the arrow keys, Enter and Space;
  #   44px buttons with translated names that say when they are on; a labelled box for a
  #   link's address. Lexxy's toolbar is its own.
  # - **You supply:** a name, from a `<label>` with `id:` or from `label:`.
  # @logical_path Forms & Inputs
  class WysiwygComponentPreview < ViewComponent::Preview
    include UIHelper

    # The default Trix editor with the accessible formatting toolbar.
    def default
    end

    # Pre-filled with initial HTML content via `value:`.
    def with_value
    end

    # Toolbar suppressed (`toolbar: false`) — a bare, still-labelled editor region.
    def without_toolbar
    end

    # The same field with Lexxy. It needs the `lexxy` gem.
    def lexxy
    end
  end
end
