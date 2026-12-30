module Workspaces
  # A community's memories in the order they happened, a year at a time. See /docs/developer/browsing.
  class TimelinesController < ApplicationController
    include WorkspaceScoped

    UNDATED = "undated".freeze

    def show
      authorize :memory, :index?
      @timeline = Memory::Timeline.new(@workspace, viewer: Current.user)
      @year = year_asked_for
      @may_add = @year.present? && @year <= Date.current.year && policy(@workspace.draft_memory(by: Current.user)).create?
      @pagy, ids = pagy(:offset, @timeline.ids_in(@year), limit: 20)
      @feed = Memory::Feed.new(@timeline.find(ids), viewer: Current.user)
    end

    private

    # Nil is the memories with no date. With no year in the address, it opens at the fullest.
    def year_asked_for
      return if params[:year] == UNDATED

      params[:year].to_s[/\A[1-9]\d{3}\z/]&.to_i || @timeline.fullest_year
    end
  end
end
