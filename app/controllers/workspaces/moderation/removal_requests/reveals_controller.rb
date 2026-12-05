module Workspaces
  module Moderation
    module RemovalRequests
      # Learning who wrote the anonymous memory a request is about. See RevealingAnAuthor.
      class RevealsController < ApplicationController
        include WorkspaceScoped
        include ModerationItems
        include RevealingAnAuthor

        private

        def item_kind = RemovalRequest
        def item_param = :removal_request_id
        def item_page = workspace_moderation_removal_request_path(@workspace, @item)
      end
    end
  end
end
