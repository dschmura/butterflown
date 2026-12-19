# Every user create and email change enqueues CheckGravatarJob, which asks gravatar.com (#914).
# Answer "none" by default so a drained queue stays off the network; a spec's own stub_request wins.
RSpec.configure do |config|
  config.before do
    stub_request(:head, %r{\Ahttps://www\.gravatar\.com/avatar/}).to_return(status: 404)
  end
end
