# frozen_string_literal: true

module LongerVideoHelpers
  # Off in config/longer_videos.yml outside development, so an example says when it means it on.
  def switch_longer_videos_on(**limits)
    allow(LongerVideos).to receive(:config).and_return({ enabled: true, minutes: 90, megabytes: 1000, good_for_days: 14, **limits })
  end
end

RSpec.configure do |config|
  config.include LongerVideoHelpers
end
