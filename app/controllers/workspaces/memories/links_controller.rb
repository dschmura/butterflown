module Workspaces
  module Memories
    # The upstream author taking a following memory's link off their memory; the other memory stays as it is.
    # MemoryLinkPolicy decides who may. See /docs/developer/memories.
    class LinksController < ApplicationController
      include WorkspaceScoped

      def destroy
        memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
        link = link_on(memory)
        authorize link
        link.remove!(by: Current.user)
        flash[:focus] = "related"
        redirect_to workspace_memory_path(@workspace, memory, anchor: "related-heading"), notice: t(".removed")
      end

      private

      # Only an active link on the viewer's own memory, from a memory they can see; anything else is not found,
      # answered exactly as an id that never existed, so the route tells nothing about links out of their sight.
      def link_on(memory)
        raise ActiveRecord::RecordNotFound unless memory.author_id == Current.user.id

        MemoryLink.active.where(upstream: memory, downstream_id: Memory.visible_to(Current.user).select(:id)).find(params[:id])
      end
    end
  end
end
