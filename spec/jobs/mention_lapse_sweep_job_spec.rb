require "rails_helper"

RSpec.describe MentionLapseSweepJob, type: :job, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:resource) { create(:memory, workspace: community, author: author, visibility: "community").resources.first }

  it "turns pending mentions unnamed once their 14 days are up, and leaves the rest" do
    overdue = resource.mention(person: community_member, by: author)
    recent = travel(10.days) { resource.mention(person: community_member, by: author) }

    travel(14.days + 1.minute) { described_class.perform_now }

    expect([ overdue.reload.state, recent.reload.state ]).to eq(%w[unnamed pending])
  end

  it "runs daily on the low queue" do
    expect(described_class.queue_name).to eq("low")
    recurring = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    expect(recurring.dig("production", "mention_lapse_sweep", "class")).to eq("MentionLapseSweepJob")
  end
end
