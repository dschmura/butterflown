module Workspaces
  module Moderation
    module RemovalRequests
      # Hiding what a request is about from everyone but its author at once, while the admins decide.
      class HidesController < ApplicationController
        include WorkspaceScoped
        include ModerationItems

        limits_changes

        def create
          @item = find_item(RemovalRequest, params[:removal_request_id])
          return already_handled unless @item.open?

          authorize @item, :hide_now?
          @item.hide_now!(by: Current.user)
          redirect_to workspace_moderation_removal_request_path(@workspace, @item), notice: t("workspaces.moderation.hidden")
        rescue RemovalRequest::AlreadyDecided, RemovalRequest::NotTheirsToAnswer
          already_handled
        end
      end
    end
  end
end
