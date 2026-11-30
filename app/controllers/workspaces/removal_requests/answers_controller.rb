module Workspaces
  module RemovalRequests
    # The author's answer to a request sent to them: keep it, with a note if they like, or remove it. Changing
    # it stays theirs to do on their own form. RemovalRequest#decide! re-checks under its lock.
    class AnswersController < ApplicationController
      include WorkspaceScoped

      ANSWERS = %w[kept removed].freeze

      def create
        @removal_request = RemovalRequest.where(workspace: @workspace).find(params[:removal_request_id])
        authorize @removal_request, :show?
        return redirect_to(home_path, alert: t(".already")) unless @removal_request.open?

        authorize @removal_request, :decide?
        answer = params[:answer].to_s
        return ask_for_an_answer unless ANSWERS.include?(answer)

        @removal_request.decide!(answer, by: Current.user, note: (params[:note] if answer == "kept"))
        redirect_to home_path, notice: answer == "kept" ? t(".kept") : t(".removed")
      rescue RemovalRequest::AlreadyDecided, RemovalRequest::NotTheirsToAnswer
        redirect_to home_path, alert: t(".already")
      end

      private

      def ask_for_an_answer
        @removal_request.errors.add(:base, :answer_missing)
        @part_shown = @removal_request.memory_resource.present?
        render "workspaces/removal_requests/show", status: :unprocessable_content
      end
    end
  end
end
