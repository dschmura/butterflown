# Cleans a newly added photo of its embedded location before it is served. See /docs/developer/memories.
class PhotoCleaningJob < ApplicationJob
  queue_as :low

  # A resource deleted before the job ran has nothing left to clean.
  discard_on ActiveJob::DeserializationError

  def perform(resource)
    resource.clean_photo!
  end
end
