module Workspaces
  # The memories "This follows from…" offers, for the memory form's search: those the author can see here whose words
  # match, keeping the one chosen while it stays in sight. Answers the form's frame. See /docs/developer/memories.
  class FollowChoicesController < ApplicationController
    include WorkspaceScoped

    # Typing asks again each time it pauses; past this, each search costs a wait.
    SEARCHES_A_MINUTE = 60

    rate_limit to: SEARCHES_A_MINUTE, within: 1.minute, only: :index, name: "follow_choices",
      by: -> { Current.user&.id || request.remote_ip }, with: -> { head :too_many_requests }

    def index
      @memory = memory_being_written
      return redirect_to(new_workspace_memory_path(@workspace)) unless turbo_frame_request?

      chosen = params[:chosen]
      @memory.follows_memory_id = chosen if chosen.is_a?(String) && chosen.present?
      @query = params[:q].squish.presence if params[:q].is_a?(String)
    end

    private

    def memory_being_written
      if params[:memory_id].present?
        Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id]).tap { |memory| authorize memory, :update? }
      else
        @workspace.draft_memory(by: Current.user).tap { |memory| authorize memory, :create? }
      end
    end
  end
end
