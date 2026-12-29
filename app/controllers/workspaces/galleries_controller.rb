module Workspaces
  # A community's photos together, each under the memory it is on, inside what the viewer can see.
  # See /docs/developer/browsing.
  class GalleriesController < ApplicationController
    include WorkspaceScoped

    def show
      authorize :memory, :index?
      gallery = Memory::Gallery.new(@workspace, viewer: Current.user)
      @pagy, page = pagy(gallery.memories.includes(:author, workspace: :memberships), limit: 12)
      @groups = gallery.groups(page)
    end
  end
end
