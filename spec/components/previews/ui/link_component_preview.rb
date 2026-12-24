# frozen_string_literal: true

module UI
  # # Link
  #
  # An underlined text link to another page, inside a sentence or on its own.
  #
  # ## Use when
  # - A sentence or a short line of text points to another page.
  #
  # ## Don't use when
  # - It does something, such as save, delete or open a dialog. Use `button`.
  # - It is part of a menu or a trail of pages. Use `navbar`, `sidebar` or
  #   `breadcrumb`.
  #
  # ## Accessibility contract
  # - **Guarantees:** always underlined; `focus-ring`; `external:` shows an icon and
  #   tells screen readers about the new tab.
  # - **You supply:** text that makes sense read on its own, and a 44px box for a link
  #   that stands alone.
  #
  # ## Related
  # `button` · `breadcrumb`
  # @logical_path Navigation
  class LinkComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # A link inside a sentence.
    def default
    end

    # Opens a new tab. An icon shows it, and screen readers hear
    # "(opens in a new tab)".
    def external
    end

    # The page the reader is on now.
    def current
    end

    # A link on its own line gets a 44px box from `class:`.
    def standalone
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a link that does something
    #
    # A link goes somewhere. Archiving a project is an action, so it needs a `button`.
    # @label Don't · a link that does something
    def dont_action
    end

    # @!endgroup
  end
end
