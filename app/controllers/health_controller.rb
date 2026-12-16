# Rails' own /up, down while a photo original's key is gone, or a stored file's when config/stored_files.yml says so.
# See /docs/developer/memories and /docs/developer/stored-files.
class HealthController < Rails::HealthController
  class << self
    # Counts on the first request only. A count that fails is not kept, so the next request counts again.
    def unreadable_originals
      @unreadable_originals ||= StoredFile::Original.unreadable_count.tap { |count| report(DeployCheck::ORIGINALS_REFUSAL, count) }
    end

    def unreadable_photo_originals
      @unreadable_photo_originals ||= MemoryResource::Photo::Original.unreadable_count.tap { |count| report(DeployCheck::PHOTO_ORIGINALS_REFUSAL, count) }
    end

    def forget_unreadable_originals! = @unreadable_originals = @unreadable_photo_originals = nil

    private

    def report(refusal, count)
      Rails.logger.error(format(refusal, environment: Rails.env, count:)) if count.positive?
    end
  end

  # Both are asked before either answers, so the log names every kind of original that lost its key.
  def show
    return super if [ self.class.unreadable_photo_originals.positive?, failing_on_unreadable_originals? ].none?

    render plain: "Service unavailable", status: :service_unavailable
  end

  private

  def failing_on_unreadable_originals?
    unreadable = self.class.unreadable_originals.positive?
    unreadable && StoredFiles.config.unreadable_originals_fail_health_check == true
  rescue ActiveRecord::ActiveRecordError => error
    Rails.logger.error("Health check could not count unreadable originals: #{error.message}")
    StoredFiles.config.unreadable_originals_fail_health_check == true
  end
end
