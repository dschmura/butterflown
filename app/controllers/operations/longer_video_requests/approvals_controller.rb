module Operations
  module LongerVideoRequests
    class ApprovalsController < BaseController
      def create
        longer_video_request = LongerVideoRequest.find(params[:longer_video_request_id])
        authorize [ :operations, longer_video_request ]

        if longer_video_request.approve!(by: Current.user)
          redirect_to operations_longer_video_requests_path, notice: t(".success")
        else
          redirect_to operations_longer_video_requests_path, alert: t(".already_answered")
        end
      end
    end
  end
end
