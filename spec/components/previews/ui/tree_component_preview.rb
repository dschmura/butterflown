# frozen_string_literal: true

module UI
  # # Tree
  #
  # A nested list for things that hold other things, such as folders and pages.
  #
  # ## Use when
  # - People look through things nested three or more levels deep, or of uneven depth.
  #
  # ## Don't use when
  # - There are one or two levels. Use `list_group` or `accordion`.
  # - It is the main navigation of your app. Use `sidebar`.
  #
  # ## Accessibility contract
  # - **Guarantees:** `role="tree"` with your label as its name; each item says its
  #   level, its position and how many items sit beside it; one Tab stop, and the
  #   arrow keys, Home, End and letters move.
  # - **You supply:** a label for the tree, and item labels that differ from their
  #   neighbors.
  #
  # ## Related
  # `list_group` · `accordion` · `sidebar`
  # @logical_path Data Display
  class TreeComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # Folders inside folders. Tab in once, then use the arrow keys or type a name.
    def default
    end

    # Pages that are links. The current one is marked, and the items around it start open.
    def links
    end

    # When an item that holds others has a page too, that page comes first inside it.
    def items_with_their_own_page
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — a tree with one level
    #
    # Nothing here opens, so the tree keys only surprise people. Use `list_group`.
    # @label Don't · a tree with one level
    def dont_one_level
    end

    # @!endgroup
  end
end
