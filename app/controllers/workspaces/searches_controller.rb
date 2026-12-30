module Workspaces
  # A community's memories by their words or by a tag, inside what the viewer can see, and its people by name. Words
  # are encrypted, so each search reads memories to match them, and searches are limited. See /docs/developer/browsing.
  class SearchesController < ApplicationController
    include WorkspaceScoped

    # More than anyone types in a minute; past it, each search costs a wait. The follow picker counts against it too.
    SEARCHES_A_MINUTE = 20
    SEARCH_SCOPE = "memory_searches".freeze

    # Tags the page lists at most, the most used first; any other is still found by searching.
    TAGS_LISTED = 200
    TAGS_IN_SIGHT = 12
    PEOPLE_SHOWN = 6

    rate_limit to: SEARCHES_A_MINUTE, within: 1.minute, only: :show, if: -> { params[:q].present? }, scope: SEARCH_SCOPE, name: "searches",
      by: -> { Current.user&.id || request.remote_ip },
      with: -> { redirect_to workspace_search_path(@workspace), alert: t("workspaces.searches.show.rate_limited") }

    def show
      authorize :memory, :index?
      tags = Tag.most_used_by(Current.user, community: @workspace, limit: TAGS_LISTED)
      @tags, @more_tags = [ tags.first(TAGS_IN_SIGHT), tags.drop(TAGS_IN_SIGHT) ].map { |some| some.sort_by(&:normalized_name) }
      @search = Memory::Search.new(params[:q].is_a?(String) ? params[:q] : "", viewer: Current.user, community: @workspace)
      @people = @search.searchable? && policy(:person).index? ? @workspace.memberships.kept.named(@search.query) : []
      found = @search.results
      ActiveRecord::Associations::Preloader.new(records: found, associations: [ :author, { workspace: :memberships } ]).call if found.any?
      @feed = Memory::Feed.new(found, viewer: Current.user)
    end
  end
end
