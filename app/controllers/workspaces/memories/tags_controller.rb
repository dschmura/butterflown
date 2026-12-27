module Workspaces
  module Memories
    # The tags on a memory and on the reflection the page was opened from: adding one of the community's words or a
    # new one, and taking one off. Asked for by a frame, each answers with the box on the memory. See /docs/developer/tags.
    class TagsController < ApplicationController
      include WorkspaceScoped

      # Tags a person can add in a few minutes of real use; past it, each one costs a wait.
      TAGS_AT_A_TIME = 30

      before_action :set_memory
      rate_limit to: TAGS_AT_A_TIME, within: 3.minutes, only: :create, name: "tags",
        by: -> { Current.user&.id || request.remote_ip },
        with: -> { too_many_at_once }

      def index
        authorize @memory, :show?
        @tags = Memory::Tags.new(@memory, viewer: Current.user, part_id: params[:part])
        @tagging = Tagging.new(taggable: @tags.part || @memory, added_by: Current.user)
        render :box if turbo_frame_request?
      end

      def create
        target = set_target
        authorize @tagging

        word = chosen_word
        return refuse(word) if word.is_a?(Symbol)

        @tagging = target.tag_with(word, by: Current.user)
        return refuse(:too_long) if @tagging.errors.include?(:tag)
        return render_page unless @tagging.persisted?

        flash[:focus] = "tags-on-#{@tags.key_for(target)}"
        redirect_to (finished? ? workspace_memory_path(@workspace, @memory) : page_for(target)), notice: t(".added", name: @tagging.tag.name)
      end

      def destroy
        tagging = Tagging.visible_to(Current.user).merge(on_this_memory).find(params[:id])
        authorize tagging
        tagging.destroy!
        flash[:focus] = "tags-on-#{tagging.taggable.is_a?(Memory) ? 'memory' : tagging.taggable_id}"
        redirect_to page_for(tagging.taggable), notice: t(".removed", name: tagging.tag.name)
      end

      private

      def set_memory
        @memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
      end

      # What the form names, and a tagging on it to ask the policy about.
      def set_target
        on = tagging_params[:on].to_s
        @tags = Memory::Tags.new(@memory, viewer: Current.user, part_id: (on unless on == "memory"))
        target = @tags.target_named(on) or raise ActiveRecord::RecordNotFound
        @tagging = Tagging.new(taggable: target, added_by: Current.user)
        target
      end

      # Done, pressed in the box with a word still typed: add it, and go back to the memory.
      def finished? = turbo_frame_request? && params[:done].present?

      def too_many_at_once
        unless turbo_frame_request?
          return redirect_to workspace_memory_tags_path(@workspace, params[:memory_id]), alert: t("workspaces.memories.tags.create.rate_limited")
        end

        set_target
        @tagging.errors.add(:name, t("workspaces.memories.tags.create.rate_limited"))
        render_page(status: :too_many_requests)
      end

      def tagging_params = params.require(:tagging).permit(:on, :tag_id, :name)

      def typed_name = tagging_params[:name].to_s.squish.presence

      # The word to add: one typed, or one from the list offered. A word that wasn't offered is answered as none
      # chosen, so the answer never tells whether it exists elsewhere.
      def chosen_word
        wanted = tagging_params[:tag_id].presence
        return :one_at_a_time if wanted && typed_name
        return typed_name if typed_name

        @tags.choices.find { |tag| tag.id.to_s == wanted }&.name || :choose_a_tag
      end

      def on_this_memory
        Tagging.where(taggable_type: "Memory", taggable_id: @memory.id)
          .or(Tagging.where(taggable_type: "MemoryResource", taggable_id: @memory.resources.select(:id)))
      end

      def page_for(target)
        workspace_memory_tags_path(@workspace, @memory, part: (target.id unless target.is_a?(Memory)))
      end

      # Each refusal is told against the field it is about, once, in plain words.
      def refuse(reason)
        @tagging.errors.delete(:tag)
        case reason
        when :too_long then @tagging.errors.add(:name, t("workspaces.memories.tags.create.too_long", count: Tag::NAME_LIMIT))
        when :one_at_a_time then @tagging.errors.add(:tag_id, t("workspaces.memories.tags.create.one_at_a_time"))
        else @tagging.errors.add(:tag_id, t("workspaces.memories.tags.create.choose_a_tag"))
        end
        render_page(keep_the_choice: reason != :one_at_a_time)
      end

      # Back with what they typed. After "not both" the list goes back to none chosen, so sending again adds the
      # word they typed.
      def render_page(keep_the_choice: true, status: :unprocessable_content)
        @typed_name = typed_name
        @chosen_tag_id = (tagging_params[:tag_id].presence if keep_the_choice)
        render (turbo_frame_request? ? :box : :index), status: status
      end
    end
  end
end
