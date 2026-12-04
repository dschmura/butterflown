module Workspaces
  module Moderation
    module Flags
      # Hiding what a flag is about from everyone but its author at once, while the admins decide.
      class HidesController < ApplicationController
        include WorkspaceScoped
        include ModerationItems

        limits_changes

        def create
          @item = find_item(Flag, params[:flag_id])
          return already_handled unless @item.open?

          authorize @item, :hide_now?
          @item.hide_now!(by: Current.user)
          redirect_to workspace_moderation_flag_path(@workspace, @item), notice: t("workspaces.moderation.hidden")
        rescue ::Moderation::Handled::AlreadyResolved, ::Moderation::Handled::NotTheirsToHandle
          already_handled
        end
      end
    end
  end
end
