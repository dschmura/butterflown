# Rails' /up, down with 503 while any photo original was encrypted with a key this app no longer holds, so Kamal
# never switches traffic to such a release. Counted once per process, lazily. See /docs/developer/memories.
class HealthController < Rails::HealthController
  def show
    count = self.class.unreadable_originals
    return super unless count.positive?

    # /up is public: what is wrong goes to the log, which Kamal prints when a deploy's health check fails.
    render plain: "Service unavailable", status: :service_unavailable
  end

  # Keys only change with a restart, and new originals always use a held key, so one answer serves the process.
  # A database error isn't kept: it fails /up as Rails would, and the next check asks again.
  def self.unreadable_originals
    @unreadable_originals ||= MemoryResource::Photo::Original.unreadable_count.tap do |count|
      Rails.logger.error(format(DeployCheck::ORIGINALS_REFUSAL, count: count)) if count.positive?
    end
  end

  def self.forget_unreadable_originals! = @unreadable_originals = nil
end
