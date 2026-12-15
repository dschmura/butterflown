# frozen_string_literal: true

require "timeout"

module ExampleDeadline
  class Exceeded < StandardError; end

  def within_example_deadline(seconds, &)
    Timeout.timeout(seconds, Exceeded, "example still running after #{seconds} seconds", &)
  end
end

RSpec.configure do |config|
  config.include ExampleDeadline
end
