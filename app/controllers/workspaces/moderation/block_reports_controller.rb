module Workspaces
  module Moderation
    # One block report, as the admins handling it read it: who reported whom, the reason and note. Never shown to the
    # admin it is about. See /docs/developer/moderation.
    class BlockReportsController < ApplicationController
      include WorkspaceScoped
      include ModerationItems

      def show
        @item = find_item(BlockReport, params[:id])
      end
    end
  end
end
