class ApplicationJob < ActiveJob::Base
  # A record deleted before its job ran leaves nothing to do; a job that must notice it rescues DeserializationError itself.
  discard_on ActiveJob::DeserializationError
end
