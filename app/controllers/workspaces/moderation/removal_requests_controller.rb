module Workspaces
  module Moderation
    # One removal request, as the admins handling it read it: what it is about, the reason, who asked when they may
    # know, what the author said before, and what they may do. See /docs/developer/moderation.
    class RemovalRequestsController < ApplicationController
      include WorkspaceScoped
      include ModerationItems

      def show
        @item = find_item(RemovalRequest, params[:id])
      end
    end
  end
end
