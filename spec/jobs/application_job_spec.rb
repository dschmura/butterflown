require "rails_helper"

RSpec.describe ApplicationJob do
  include ActiveJob::TestHelper

  def job_taking_a_record(&body)
    stub_const("RecordTakingJob", Class.new(described_class) do
      class_eval(&body) if body
      def perform(record) = record.touch
    end)
  end

  it "discards a job whose record was deleted before it ran" do
    job = job_taking_a_record
    record = create(:stored_file)
    job.perform_later(record)
    record.destroy!

    expect { perform_enqueued_jobs(only: job) }.not_to raise_error
  end

  it "lets a job that must notice a vanished record raise instead" do
    job = job_taking_a_record { rescue_from(ActiveJob::DeserializationError) { |error| raise error } }
    record = create(:stored_file)
    job.perform_later(record)
    record.destroy!

    expect { perform_enqueued_jobs(only: job) }.to raise_error(ActiveJob::DeserializationError)
  end
end
