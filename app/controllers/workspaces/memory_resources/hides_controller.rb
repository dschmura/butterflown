module Workspaces
  module MemoryResources
    # "Hide this for me" on one reflection or part: done at once, undone any time, and nobody is told.
    # PersonalHidePolicy decides. See /docs/developer/moderation.
    class HidesController < ApplicationController
      include WorkspaceScoped

      before_action :set_resource

      def create
        authorize PersonalHide.new(user: Current.user, memory_resource: @resource)
        @resource.hide_for!(Current.user)
        flash[:undo] = { "message" => t(".hidden", app_name: t("application.name")), "workspace" => @workspace.slug, "memory_resource_id" => @resource.id }
        redirect_to workspace_memory_path(@workspace, @resource.memory_id)
      end

      def destroy
        authorize PersonalHide.new(user: Current.user, memory_resource: @resource)
        @resource.show_again_to!(Current.user)
        redirect_to workspace_memory_path(@workspace, @resource.memory_id, anchor: "reflection-#{@resource.id}"), notice: t(".shown")
      end

      private

      # What they hid for themselves still counts as theirs to see, so it can be brought back.
      def set_resource
        @resource = MemoryResource.visible_to(Current.user, counting_hidden_for_me: true)
          .where(memory_id: Memory.visible_to(Current.user, counting_hidden_for_me: true).where(workspace: @workspace).select(:id))
          .find(params[:memory_resource_id])
      end
    end
  end
end
