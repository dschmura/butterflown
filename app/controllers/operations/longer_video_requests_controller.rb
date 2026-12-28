module Operations
  class LongerVideoRequestsController < BaseController
    def index
      authorize [ :operations, LongerVideoRequest ]
      @pagy, @requests = pagy(:offset, LongerVideoRequest.waiting_first.includes(:user, :workspace))
    end
  end
end
