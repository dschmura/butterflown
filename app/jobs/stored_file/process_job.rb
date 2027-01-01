class StoredFile::ProcessJob < ApplicationJob
  # A recording cleans for minutes, so it waits on a worker of its own and never holds up an image; a video, which can take
  # half an hour, on another, so it never holds up a recording of sound either.
  QUEUES = { "audio" => :stored_files_media, "video" => :stored_files_video }.freeze

  queue_as { QUEUES.fetch(arguments.first.kind, :stored_files) }
  queue_with_priority { arguments.first.turn }
  limits_concurrency to: 1, key: ->(stored_file, _revision) { stored_file }, duration: StoredFile::STUCK_AFTER
  # Pinned, not left to load_defaults: a fork on older defaults would run the job before its claim commits.
  self.enqueue_after_transaction_commit = true
  retry_on HotCell::TransientFailure, wait: :polynomially_longer, attempts: 5 do |job, _error|
    stored_file, revision = job.arguments
    stored_file.fail_unavailable!(revision)
  end

  retry_on StoredFile::Processing::SlowDrawing, wait: 5.minutes, attempts: 2, priority: 10 do |job, error|
    stored_file, revision = job.arguments
    Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: stored_file.id }, source: "stored_file.process")
    stored_file.fail_too_large!(revision)
  end

  def perform(stored_file, revision)
    stored_file.process(revision)
  end
end
