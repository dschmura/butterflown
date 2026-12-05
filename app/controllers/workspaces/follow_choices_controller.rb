module Workspaces
  # The memories "This follows from…" offers, for the memory form's search: those the author can see here whose words
  # match, keeping the one chosen while it stays in sight. Answers the form's frame. See /docs/developer/memories.
  class FollowChoicesController < ApplicationController
    include WorkspaceScoped

    # The same search as the search page, so the same allowance: one counter for both.
    rate_limit to: SearchesController::SEARCHES_A_MINUTE, within: 1.minute, only: :index,
      scope: SearchesController::SEARCH_SCOPE, name: "searches",
      by: -> { Current.user&.id || request.remote_ip }, with: -> { @searches_spent = true }

    def index
      @memory = memory_being_written
      return redirect_to(new_workspace_memory_path(@workspace)) unless turbo_frame_request?

      chosen = params[:chosen]
      @memory.follows_memory_id = chosen if chosen.is_a?(String) && chosen.present?
      # Past the allowance the list goes back to the newest, saying why, so the form never loses its field.
      @query = params[:q].squish.presence if params[:q].is_a?(String) && !@searches_spent
    end

    private

    # Only their own memory: anyone else's, seen or not, is not found, like one that never was.
    def memory_being_written
      if params[:memory_id].present?
        Memory.visible_to(Current.user).where(workspace: @workspace, author: Current.user).find(params[:memory_id])
          .tap { |memory| authorize memory, :update? }
      else
        @workspace.draft_memory(by: Current.user).tap { |memory| authorize memory, :create? }
      end
    end
  end
end
