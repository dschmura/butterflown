module Workspaces
  module Moderation
    module RemovalRequests
      # Passing a request about an anonymous memory to its author, who answers without anyone learning who they are.
      # It can't be taken back, so it asks first.
      class RelaysController < ApplicationController
        include WorkspaceScoped
        include ModerationItems

        limits_changes only: :create

        def new
          @item = authorize(find_item(RemovalRequest, params[:removal_request_id]), :relay?)
        end

        def create
          @item = find_item(RemovalRequest, params[:removal_request_id])
          return already_handled unless @item.open?

          authorize @item, :relay?
          @item.relay!(by: Current.user)
          redirect_to workspace_moderation_removal_request_path(@workspace, @item), notice: t("workspaces.moderation.relayed")
        rescue RemovalRequest::AlreadyDecided, RemovalRequest::NotTheirsToAnswer
          already_handled
        end
      end
    end
  end
end
