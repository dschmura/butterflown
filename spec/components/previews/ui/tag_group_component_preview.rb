# frozen_string_literal: true

module UI
  # # Tag group
  #
  # What is chosen already, as a list of tags the person can remove.
  #
  # ## Use when
  # - People see what is chosen and take things away: recipients, topics, filters in use.
  #
  # ## Don't use when
  # - They choose from a small set that stays in view. Use `chip_group`.
  # - Nothing can be removed. Use `badge`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a named group with a real list; a 44px button on each tag, named
  #   "Remove Ada"; focus moves to the next tag, then the previous, then the group; a
  #   status region says what was removed.
  # - **You supply:** `label:`, and tags whose labels differ.
  #
  # ## Related
  # `chip_group` · `combobox` · `badge`
  # @logical_path Forms & Inputs
  class TagGroupComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # Remove a tag. Focus moves to the next one, and the form no longer sends it.
    def default
    end

    # A tag's text can be a link. Its Remove button stays a separate target.
    def with_links
    end

    # Nothing is chosen yet. The `empty` slot says what to do about it.
    def with_nothing_chosen
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — use it for labels nobody can remove
    #
    # Every tag gets a Remove button. For a status or a category that is only shown,
    # use `badge`.
    # @label Don't · labels nobody can remove
    def dont_use_for_labels
    end

    # @!endgroup
  end
end
