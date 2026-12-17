# frozen_string_literal: true

# The test cache keeps nothing, so limits count in a store of their own. Call it after signing in, so signing in spends nothing.
module RateLimitCounting
  def count_rate_limits_in_memory
    counts = ActiveSupport::Cache::MemoryStore.new
    allow(Rails.cache).to receive(:increment) { |*args, **options| counts.increment(*args, **options) }
    allow(Rails.cache).to receive(:decrement) { |*args, **options| counts.decrement(*args, **options) }
  end
end

RSpec.configure do |config|
  config.include RateLimitCounting
end
