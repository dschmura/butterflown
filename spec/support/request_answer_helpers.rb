# What a request answered, so specs can compare refusals whole: a GET of the path, or whatever the block sends.
# And rate limits counted for real, in a store of this example's own, instead of the test cache that counts nothing.
module RequestAnswerHelpers
  def answer_of(path = nil, headers: {})
    block_given? ? yield : get(path, headers: headers)
    [ response.status, response.location, flash[:alert] ]
  end

  def with_real_rate_limits
    counts = ActiveSupport::Cache::MemoryStore.new
    allow(Rails.cache).to receive(:increment).and_wrap_original { |_original, *args, **options| counts.increment(*args, **options) }
  end
end

RSpec.configure do |config|
  config.include RequestAnswerHelpers, type: :request
end
