# frozen_string_literal: true

require "rails_helper"

RSpec.describe "config/queue.yml", type: :config do
  def workers(environment)
    ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/queue.yml")).fetch(environment).fetch("workers")
  end

  it "polls stored_files in a worker of its own, one thread, so a long stored file never holds up mailers" do
    %w[development test production].each do |environment|
      polling = workers(environment).select { |worker| Array(worker["queues"]).include?("stored_files") }

      expect(polling.map { |worker| [ worker["queues"], worker["threads"] ] }).to eq([ [ [ "stored_files" ], 1 ] ])
    end
  end
end
