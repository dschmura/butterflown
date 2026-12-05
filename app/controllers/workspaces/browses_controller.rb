module Workspaces
  # Ways into a community's memories: searching their words, its tags, and its people. Only the words the viewer
  # knows, each leading to the feed filtered by it. See /docs/developer/browsing.
  class BrowsesController < ApplicationController
    include WorkspaceScoped

    # Words the page lists at most, the most used first; any other is still found by searching.
    TAGS_LISTED = 200

    def show
      authorize :memory, :index?
      @tags = Tag.most_used_by(Current.user, community: @workspace, limit: TAGS_LISTED).sort_by(&:normalized_name)
    end
  end
end
