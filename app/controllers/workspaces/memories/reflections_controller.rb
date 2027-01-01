module Workspaces
  module Memories
    # A member's reflection on a memory: their words and photos, written, changed or deleted together.
    # ReflectionPolicy decides who may; Memory::Reflecting holds the parts. See /docs/developer/screens.
    class ReflectionsController < ApplicationController
      include WorkspaceScoped

      before_action :set_reflecting

      def new
        authorize @reflecting.words, :create?, policy_class: ReflectionPolicy
      end

      def create
        authorize @reflecting.words, :create?, policy_class: ReflectionPolicy
        @reflecting.own_resources_attributes = resource_params
        if @reflecting.save
          redirect_to workspace_memory_path(@workspace, @memory), notice: t(".saved")
        else
          render :new, status: :unprocessable_content
        end
      end

      def edit
        authorize @reflecting.words, :update?, policy_class: ReflectionPolicy
        refuse_while_held
      end

      def update
        authorize @reflecting.words, :update?, policy_class: ReflectionPolicy
        return if refuse_while_held

        @reflecting.own_resources_attributes = resource_params
        if @reflecting.save
          redirect_to workspace_memory_path(@workspace, @memory), notice: t(".saved")
        else
          render :edit, status: :unprocessable_content
        end
      end

      def destroy
        authorize @reflecting.words, :destroy?, policy_class: ReflectionPolicy
        @reflecting.destroy!
        redirect_to workspace_memory_path(@workspace, @memory), notice: t(".deleted")
      end

      private

      # The writer's own parts on a memory they can see; a deleted or withdrawn original is out of reach here.
      def set_reflecting
        @memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
        @reflecting = Memory::Reflecting.new(memory: @memory, writer: Current.user)
      end

      # Words and photo fields only, and tags from whoever may tag there; a part's kind only when it is added, and never anyone's ids but the writer's,
      # which Memory::Reflecting checks against their own parts.
      def resource_params
        tags = policy(Tagging.new(taggable: @memory, added_by: Current.user)).create? ? MemoryResource::TaggedFromTheForm::TAG_FIELDS : []
        MemoryResource.captions_only((params.require(:reflection).permit(own_resources_attributes: [ *MemoryResource::Photo::SENT, *tags, *%i[id kind body words place_key _destroy] ])[:own_resources_attributes] || {}).to_h)
      end

      def refuse_while_held
        return false unless @reflecting.held_by_moderation?

        redirect_to workspace_memory_path(@workspace, @memory), alert: t("workspaces.memories.reflections.held")
        true
      end
    end
  end
end
