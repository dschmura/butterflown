module Workspaces
  module RemovalRequests
    # The requester taking a request the author kept, or left unanswered for 3 days, to the admins, once.
    class EscalationsController < ApplicationController
      include WorkspaceScoped

      def create
        request = RemovalRequest.where(workspace: @workspace).find(params[:removal_request_id])
        authorize request, :show?
        return redirect_to(workspace_removal_request_path(@workspace, request), alert: t(".already")) unless request.escalatable?

        authorize request, :escalate?
        request.escalate!(by: Current.user)
        redirect_to workspace_removal_request_path(@workspace, request), notice: t(".sent")
      rescue RemovalRequest::NotEscalatable
        redirect_to workspace_removal_request_path(@workspace, request), alert: t(".already")
      end
    end
  end
end
