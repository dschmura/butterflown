# Deletes requests made over 180 days ago, answered or not. A video already allowed keeps its own mark.
class LongerVideoRequestSweepJob < ApplicationJob
  queue_as :low

  def perform
    LongerVideoRequest.stale.in_batches(of: 100, &:delete_all)
  end
end
