require "rails_helper"

RSpec.describe DeletedMemoriesSweepJob, type: :job do
  it "purges memories their author deleted more than 90 days ago" do
    deleted = create(:memory, visibility: "community").tap(&:discard!)
    kept = create(:memory, visibility: "community")

    travel_to(90.days.from_now + 1.minute) { described_class.perform_now }

    expect([ Memory.exists?(deleted.id), Memory.exists?(kept.id) ]).to eq([ false, true ])
  end
end
