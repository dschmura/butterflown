module Workspaces
  module Memories
    # The upstream author taking a following memory's link off their memory; the other memory stays as it is.
    # MemoryLinkPolicy decides who may. See /docs/developer/memories.
    class LinksController < ApplicationController
      include WorkspaceScoped

      def destroy
        memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
        link = MemoryLink.active.where(upstream: memory).find(params[:id])
        authorize link
        link.remove!(by: Current.user)
        redirect_to workspace_memory_path(@workspace, memory, anchor: "related-heading"), notice: t(".removed")
      end
    end
  end
end
