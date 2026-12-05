module Workspaces
  # Searching a community's memories by their words, inside what the viewer can see. Words are encrypted, so each
  # search reads memories to match them, and searches are limited. See /docs/developer/browsing.
  class SearchesController < ApplicationController
    include WorkspaceScoped

    # More than anyone types in a minute; past it, each search costs a wait. The follow picker counts against it too.
    SEARCHES_A_MINUTE = 20
    SEARCH_SCOPE = "memory_searches".freeze

    rate_limit to: SEARCHES_A_MINUTE, within: 1.minute, only: :show, scope: SEARCH_SCOPE, name: "searches",
      by: -> { Current.user&.id || request.remote_ip },
      with: -> { redirect_to workspace_browse_path(@workspace), alert: t("workspaces.searches.show.rate_limited") }

    def show
      authorize :memory, :index?
      @search = Memory::Search.new(params[:q].is_a?(String) ? params[:q] : "", viewer: Current.user, community: @workspace)
      found = @search.results
      ActiveRecord::Associations::Preloader.new(records: found, associations: [ :author, { workspace: :memberships } ]).call if found.any?
      @feed = Memory::Feed.new(found, viewer: Current.user)
    end
  end
end
