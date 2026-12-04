module Workspaces
  module Moderation
    # One flag, as the admins handling it read it: what it is about, the reason, who raised it when they may know,
    # and what they may do. See /docs/developer/moderation.
    class FlagsController < ApplicationController
      include WorkspaceScoped
      include ModerationItems

      def show
        @item = find_item(Flag, params[:id])
      end
    end
  end
end
