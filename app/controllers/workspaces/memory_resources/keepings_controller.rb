module Workspaces
  module MemoryResources
    # "Keep this as my own memory", once the original is out of the writer's sight. MemoryResource::Keeping holds
    # the rules; ReflectionPolicy#keep_as_memory? decides who may. See /docs/developer/memories.
    class KeepingsController < ApplicationController
      include WorkspaceScoped

      before_action :set_reflection

      def new
        authorize @reflection, :keep_as_memory?, policy_class: ReflectionPolicy
      end

      def create
        authorize @reflection, :keep_as_memory?, policy_class: ReflectionPolicy
        kept = @reflection.keep_as_memory!(visibility: visibility)
        redirect_to workspace_memory_path(@workspace, kept), notice: t(".kept")
      rescue MemoryResource::FilesNotReady
        redirect_to new_workspace_memory_resource_keeping_path(@workspace, @reflection), alert: t(".files_not_ready")
      rescue MemoryResource::NotKeepable, ActiveRecord::RecordInvalid
        redirect_to home_path, alert: t(".not_keepable")
      end

      private

      # Their own words, as they still see them; the original is never reached from here.
      def set_reflection
        @reflection = MemoryResource.visible_to(Current.user).where(contributor: Current.user, kind: "written_reflection")
          .find(params[:memory_resource_id])
      end

      # Only a real audience, and only them unless they chose another.
      def visibility
        chosen = params.dig(:keeping, :visibility).to_s
        (Memory::AUDIENCES - [ "specific_people" ]).include?(chosen) ? chosen : "only_me"
      end
    end
  end
end
