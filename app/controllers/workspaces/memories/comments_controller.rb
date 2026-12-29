module Workspaces
  module Memories
    # Comments under a memory or under a reflection on it: posted, changed by their writer, or taken down by
    # whoever CommentPolicy allows. See /docs/developer/comments.
    class CommentsController < ApplicationController
      include WorkspaceScoped

      before_action :set_memory
      before_action :set_comment, only: %i[edit update destroy]

      def create
        @comment = Comment.new(commentable: commentable, author: Current.user, words: comment_params[:words])
        authorize @comment
        if @comment.save
          lead_to(@comment)
          redirect_to comment_path(@comment), notice: t(".posted")
        else
          @reading = Memory::Reading.new(@memory, viewer: Current.user)
          render "workspaces/memories/show", status: :unprocessable_content
        end
      end

      def edit
        authorize @comment
      end

      def update
        authorize @comment
        if @comment.update(words: comment_params[:words])
          lead_to(@comment)
          redirect_to comment_path(@comment), notice: t(".saved")
        else
          render :edit, status: :unprocessable_content
        end
      end

      def destroy
        authorize @comment
        @comment.destroy!
        place = @comment.on_reflection? ? "reflection-#{@comment.commentable_id}" : "comments-heading"
        flash[:focus] = place
        redirect_to workspace_memory_path(@workspace, @memory, anchor: place), notice: t(".taken_down")
      end

      private

      def set_memory
        @memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
      end

      def set_comment
        @comment = Comment.visible_to(Current.user).where(memory: @memory).find(params[:id])
      end

      # Words, and which reflection on this memory it goes under; never whose it is.
      def comment_params = params.require(:comment).permit(:words, :reflection_id)

      def commentable
        return @memory if comment_params[:reflection_id].blank?

        MemoryResource.visible_to(Current.user).where(memory: @memory).find(comment_params[:reflection_id])
      end

      # Turbo follows a redirect without its anchor, so the page is told where the keyboard goes.
      def lead_to(comment)
        flash[:focus] = "comment-#{comment.id}"
      end

      def comment_path(comment) = workspace_memory_path(@workspace, @memory, anchor: "comment-#{comment.id}")
    end
  end
end
