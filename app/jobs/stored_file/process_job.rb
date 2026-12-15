class StoredFile::ProcessJob < ApplicationJob
  queue_as :stored_files
  limits_concurrency to: 1, key: ->(stored_file, _revision) { stored_file }, duration: StoredFile::STUCK_AFTER
  discard_on ActiveJob::DeserializationError

  def perform(stored_file, revision)
    stored_file.process(revision)
  end
end
