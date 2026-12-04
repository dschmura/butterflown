module Workspaces
  module Moderation
    module Flags
      # Learning who wrote the anonymous memory a flag is about. See RevealingAnAuthor.
      class RevealsController < ApplicationController
        include WorkspaceScoped
        include ModerationItems
        include RevealingAnAuthor

        private

        def item_kind = Flag
        def item_param = :flag_id
        def item_page = workspace_moderation_flag_path(@workspace, @item)
      end
    end
  end
end
