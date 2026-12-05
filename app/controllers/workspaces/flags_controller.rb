module Workspaces
  # Flagging a memory, a reflection or a comment for the admins, with a reason. Nothing changes for anyone else.
  # Flag holds the rules; FlagPolicy decides who may. See /docs/developer/moderation.
  class FlagsController < ApplicationController
    include WorkspaceScoped
    include FlaggableFinding

    def new
      @flag = Flag.new(flaggable: flaggable(params[:flaggable_type], params[:flaggable_id]), flagger: Current.user)
      authorize @flag
    end

    def create
      @flag = Flag.new(flaggable: flaggable(flag_params[:flaggable_type], flag_params[:flaggable_id]), flagger: Current.user,
        reason: flag_params[:reason])
      authorize @flag
      if @flag.save
        redirect_to back_to(@flag.flagged_memory), notice: t(".sent")
      else
        render :new, status: :unprocessable_content
      end
    end

    private

    def flag_params = params.require(:flag).permit(:flaggable_type, :flaggable_id, :reason)

    def back_to(memory)
      Memory.visible_to(Current.user).exists?(memory.id) ? workspace_memory_path(@workspace, memory) : workspace_path(@workspace)
    end
  end
end
