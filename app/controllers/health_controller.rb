# Rails' own /up, plus a count of originals whose key the app lost: once per process, and an error only when a fork turns it on.
class HealthController < Rails::HealthController
  class << self
    # Counts on the first request only. A count that fails is not kept, so the next request counts again.
    def unreadable_originals
      @unreadable_originals ||= StoredFile::Original.unreadable_count.tap { |count| report(count) }
    end

    def forget_unreadable_originals! = @unreadable_originals = nil

    private

    def report(count)
      Rails.logger.error(format(DeployCheck::ORIGINALS_REFUSAL, environment: Rails.env, count:)) if count.positive?
    end
  end

  def show
    return super unless failing_on_unreadable_originals?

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
