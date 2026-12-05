module Workspaces
  module Moderation
    module BlockReports
      # Closing a block report once the admins have dealt with it. BlockReport#resolve! re-checks under its lock.
      class ResolutionsController < ApplicationController
        include WorkspaceScoped
        include ModerationItems

        limits_changes

        def create
          @item = find_item(BlockReport, params[:block_report_id])
          return already_handled unless @item.open?

          authorize @item, :resolve?
          @item.resolve!(by: Current.user)
          redirect_to workspace_moderation_path(@workspace), notice: t("workspaces.moderation.block_report_closed")
        rescue ::Moderation::Handled::AlreadyResolved, ::Moderation::Handled::NotTheirsToHandle
          already_handled
        end
      end
    end
  end
end
