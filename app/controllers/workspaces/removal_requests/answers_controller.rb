module Workspaces
  module RemovalRequests
    # The author's answer to a request sent to them: keep it, with a note if they like, or remove it. Changing
    # it stays theirs to do on their own form. RemovalRequest#decide! re-checks under its lock.
    class AnswersController < ApplicationController
      include WorkspaceScoped

      ANSWERS = %w[kept removed].freeze

      def create
        request = RemovalRequest.where(workspace: @workspace).find(params[:removal_request_id])
        authorize request, :decide?
        answer = params[:answer].to_s
        raise Pundit::NotAuthorizedError unless ANSWERS.include?(answer)

        request.decide!(answer, by: Current.user, note: (params[:note] if answer == "kept"))
        redirect_to home_path, notice: answer == "kept" ? t(".kept") : t(".removed")
      rescue RemovalRequest::AlreadyDecided, RemovalRequest::NotTheirsToAnswer
        redirect_to home_path, alert: t(".already")
      end
    end
  end
end
