require "rails_helper"

RSpec.describe MentionLapseSweepJob, type: :job, community_members: true do
  it "turns pending mentions unnamed once their 14 days are up, and leaves the rest" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

    overdue = resource.mention(person: member_in(community), by: author)
    recent = travel(10.days) { resource.mention(person: member_in(community), by: author) }

    travel(14.days + 1.minute) { described_class.perform_now }

    expect([ overdue.reload.state, recent.reload.state ]).to eq(%w[unnamed pending])
  end

  it "runs daily on the low queue" do
    expect(described_class.queue_name).to eq("low")
    recurring = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    expect(recurring.dig("production", "mention_lapse_sweep", "class")).to eq("MentionLapseSweepJob")
  end
end
