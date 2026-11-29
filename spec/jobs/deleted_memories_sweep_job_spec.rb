require "rails_helper"

RSpec.describe DeletedMemoriesSweepJob, type: :job do
  it "purges memories their author deleted more than 90 days ago" do
    deleted = create(:memory, visibility: "community").tap(&:discard!)
    kept = create(:memory, visibility: "community")

    travel(90.days + 1.minute) { described_class.perform_now }

    expect([ Memory.exists?(deleted.id), Memory.exists?(kept.id) ]).to eq([ false, true ])
  end

  it "runs daily" do
    entry = YAML.load_file(Rails.root.join("config/recurring.yml"), aliases: true).values.flat_map(&:values)
      .find { |job| job.is_a?(Hash) && job["class"] == described_class.name }

    expect(entry).to include("schedule" => a_string_matching(/every day/))
  end
end
