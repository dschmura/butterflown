require "rails_helper"

RSpec.describe PhotoCleaningJob, :photos, type: :job, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  it "cleans the photo it was queued for" do
    photo = photo_on(memory, by: author)

    described_class.perform_now(photo)

    expect(photo.reload).to be_ready_to_serve
    expect(embedded_location?(photo.photo.download)).to be(false)
  end

  it "is dropped for a resource that has gone by the time it runs" do
    photo = photo_on(memory, by: author)
    photo.destroy!

    expect { perform_enqueued_jobs(only: described_class) }.not_to raise_error
    expect(enqueued_jobs.select { |job| job[:job] == described_class }).to be_empty
  end

  it "runs on the low queue" do
    expect(described_class.queue_name).to eq("low")
  end
end
