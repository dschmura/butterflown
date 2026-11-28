require "rails_helper"

RSpec.describe RemovalRequestEscalationJob, type: :job, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:admin) { community_member(:admin) }
  let(:author) { community_member }
  let(:resource) { create(:memory, workspace: community, author: author, visibility: "community").resources.first }

  def ask(to: "author", by: community_member)
    RemovalRequest.create!(memory_resource: resource, requester: by, recipients: to, reason: "Please take it down")
  end

  it "passes an author-route request the author left unanswered for 3 days to the admins" do
    admin
    silent = ask

    travel(3.days + 1.minute) { described_class.perform_now }

    expect(silent.reload).to have_attributes(recipients: "admins", open?: true, escalated_at: be_present)
    expect(silent.due_at).to eq(silent.escalated_at + 3.days)
    expect(silent.handled_by?(admin)).to be(true)
    expect(ActivityLog.where(trackable: silent, action: "removal_request.escalated")).to exist
  end

  it "leaves requests still inside their 3 days, already answered, or already with the admins" do
    waiting = ask
    answered = ask.tap { |request| request.decide!("kept", by: author) }
    with_admins = ask(to: "admins")

    travel(1.day) { described_class.perform_now }
    travel(4.days) { described_class.perform_now }

    expect([ waiting, answered, with_admins ].map { |request| request.reload.recipients }).to eq(%w[admins author admins])
    expect(answered.reload.outcome).to eq("kept")
    expect(with_admins.reload.escalated_at).to be_nil
  end

  it "re-checks each request under its lock, so an answer landing first wins" do
    request = ask
    stale = RemovalRequest.find(request.id)
    request.decide!("removed", by: author)

    travel(4.days) { stale.escalate_overdue! }

    expect(request.reload).to have_attributes(recipients: "author", outcome: "removed", escalated_at: nil)
  end

  it "leaves a request with the admins, or one still inside its 3 days, even when asked directly" do
    with_admins = ask(to: "admins")
    waiting = ask

    travel(4.days) { with_admins.escalate_overdue! }
    waiting.escalate_overdue!

    expect([ with_admins.reload.escalated_at, waiting.reload.escalated_at ]).to eq([ nil, nil ])
    expect(waiting.recipients).to eq("author")
  end

  it "runs hourly on the low queue" do
    expect(described_class.queue_name).to eq("low")
    recurring = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    expect(recurring.dig("production", "removal_request_escalation", "class")).to eq("RemovalRequestEscalationJob")
  end
end
