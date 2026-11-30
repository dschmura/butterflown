module Workspaces
  module Memories
    # "Hide this memory for me": asked once, since it takes the reflections and comments with it, done at once,
    # and undone any time. Nobody is told. PersonalHidePolicy decides. See /docs/developer/moderation.
    class HidesController < ApplicationController
      include WorkspaceScoped

      def new
        @memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
        authorize PersonalHide.new(user: Current.user, memory: @memory)
      end

      def create
        @memory = Memory.visible_to(Current.user, counting_hidden_for_me: true).where(workspace: @workspace).find(params[:memory_id])
        authorize PersonalHide.new(user: Current.user, memory: @memory)
        @memory.hide_for!(Current.user)
        flash[:undo] = { "message" => t(".hidden", app_name: t("application.name")), "workspace" => @workspace.slug, "memory_id" => @memory.id }
        redirect_to workspace_path(@workspace)
      end

      def destroy
        @memory = Memory.visible_to(Current.user, counting_hidden_for_me: true).where(workspace: @workspace).find(params[:memory_id])
        authorize PersonalHide.new(user: Current.user, memory: @memory)
        @memory.show_again_to!(Current.user)
        redirect_to workspace_memory_path(@workspace, @memory), notice: t(".shown")
      end
    end
  end
end
