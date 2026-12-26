# frozen_string_literal: true

module UI
  # # Toolbar
  #
  # A named row or column of controls that act on the same thing.
  #
  # ## Use when
  # - Three or more controls act on the same thing: an editor, a list, a picture.
  #
  # ## Don't use when
  # - There are only one or two controls. Put them on the page as they are.
  # - The items are links to other pages. Use `navbar` or `sidebar`.
  #
  # ## Accessibility contract
  # - **Guarantees:** `role="toolbar"` with your label as its name; one Tab stop, and
  #   arrow keys between the controls.
  # - **You supply:** a label, and a name for each control.
  #
  # ## Related
  # `button_group` · `toggle_group` · `menubar`
  # @logical_path Actions
  class ToolbarComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # Toggles and a button that act on one text. Tab in once, then use the arrow keys.
    def default
    end

    # Right and Left move the cursor in the search box, and leave it at its edge.
    def with_text_box
    end

    # Up and Down move between the controls.
    def vertical
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — page links in a toolbar
    #
    # People expect to Tab from link to link, and to find them in a list of landmarks.
    # Use `navbar` or `sidebar`.
    # @label Don't · page links in a toolbar
    def dont_page_links
    end

    # @!endgroup
  end
end
