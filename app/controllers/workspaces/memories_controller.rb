module Workspaces
  # A community's feed and the page of one memory. Every read goes through Memory.visible_to.
  # See /docs/developer/screens.
  class MemoriesController < ApplicationController
    include WorkspaceScoped

    def index
      authorize :memory, :index?
      feed = Memory.visible_to(Current.user).hiding_authors_blocked_by(Current.user).where(workspace: @workspace)
        .includes(:author, workspace: :memberships).order(created_at: :desc, id: :desc)
      @pagy, page = pagy(feed, limit: 20)
      @feed = Memory::Feed.new(page, viewer: Current.user)
    end

    def show
      memory = Memory.visible_to(Current.user).where(workspace: @workspace)
        .includes(:author, workspace: :memberships).find(params[:id])
      authorize memory
      @reading = Memory::Reading.new(memory, viewer: Current.user)
    end
  end
end
