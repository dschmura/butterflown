module Workspaces
  module Moderation
    module Flags
      # The admins' answer to a flag: removed, changed or kept. Flag#resolve! re-checks under its lock.
      class ResolutionsController < ApplicationController
        include WorkspaceScoped
        include ModerationItems

        limits_changes

        def create
          @item = find_item(Flag, params[:flag_id])
          return already_handled unless @item.open?

          authorize @item, :resolve?
          outcome = params[:outcome].to_s
          return ask_for_an_outcome unless Flag::OUTCOMES.include?(outcome)

          @item.resolve!(outcome, by: Current.user)
          redirect_to workspace_moderation_path(@workspace), notice: t("workspaces.moderation.answered", outcome: t("workspaces.audit_logs.show.outcomes.#{outcome}"))
        rescue ::Moderation::Handled::AlreadyResolved, ::Moderation::Handled::NotTheirsToHandle
          already_handled
        end

        private

        def ask_for_an_outcome
          @item.errors.add(:outcome, :blank)
          render "workspaces/moderation/flags/show", status: :unprocessable_content
        end
      end
    end
  end
end
