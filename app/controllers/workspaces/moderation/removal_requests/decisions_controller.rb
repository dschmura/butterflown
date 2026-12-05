module Workspaces
  module Moderation
    module RemovalRequests
      # The admins' answer to a request: removed, changed or kept. RemovalRequest#decide! re-checks under its lock.
      class DecisionsController < ApplicationController
        include WorkspaceScoped
        include ModerationItems

        limits_changes

        def create
          @item = find_item(RemovalRequest, params[:removal_request_id])
          return already_handled unless @item.open?

          authorize @item, :decide?
          outcome = params[:outcome].to_s
          return ask_for_an_outcome unless RemovalRequest::OUTCOMES.include?(outcome)

          @item.decide!(outcome, by: Current.user)
          redirect_to workspace_moderation_path(@workspace), notice: t("workspaces.moderation.answered", outcome: t("workspaces.audit_logs.show.outcomes.#{outcome}"))
        rescue RemovalRequest::AlreadyDecided, RemovalRequest::NotTheirsToAnswer
          already_handled
        end

        private

        def ask_for_an_outcome
          @item.errors.add(:outcome, :blank)
          render "workspaces/moderation/removal_requests/show", status: :unprocessable_content
        end
      end
    end
  end
end
