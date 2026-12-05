require "rails_helper"

# A block is never told: every page the other person opens reads as before, and nothing is sent, logged or queued.
# /docs/developer/blocks
RSpec.describe "Blocking is silent", type: :request, community_members: true, taking_part: true do
  # The page as rendered, less what each request or sign-in makes new (tokens, nonces, the draft key) and the
  # community switcher, which orders itself by recent visits.
  def page_text(path)
    get path
    per_session = /(name="(?:csrf-token|csp-nonce|form-draft-session-key|form-draft-session-scope)" content="|name="authenticity_token" value="|data-biscuit-csrf-token-value="|nonce=")[^"]*/
    response.body.gsub(per_session, '\1').lines.grep_v(/role="menuitem"/).join
  end

  # In a browser of their own, so the account switcher holds only them.
  def pages_of(viewer, other, shared:, community:)
    reset!
    sign_in(viewer)
    get workspace_path(community)
    [ workspace_path(community), workspace_people_path(community), workspace_person_path(community, membership_of(other, community)),
      workspace_memory_path(community, shared), settings_blocks_path ].to_h { |path| [ path, page_text(path) ] }
  end

  def blocked_silently(blocker, blocked, community:, shared:)
    before = pages_of(blocked, blocker, shared:, community:)
    reset!
    sign_in(blocker)
    expect { yield }.not_to change {
      [ Noticed::Notification.count, Noticed::Event.count, ActivityLog.count, ActionMailer::Base.deliveries.size,
        ActiveJob::Base.queue_adapter.enqueued_jobs.size ]
    }
    expect(changed_lines(before, pages_of(blocked, blocker, shared:, community:))).to be_empty
  end

  def changed_lines(before, after)
    before.flat_map do |path, page|
      ((page.lines - after[path].lines).map { |line| "#{path} - #{line.strip}" } +
        (after[path].lines - page.lines).map { |line| "#{path} + #{line.strip}" }).map { |line| line[0, 300] }
    end
  end

  it "leaves every page the blocked person sees as it was" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(community, "Cleo", "Marsh")
    shared = community_memory(community, cleo, body: "The regatta, in the rain.")
    person_in(community, "Pat", "Lind", :admin)
    freeze_time

    blocked_silently(ana, ben, community:, shared:) { post workspace_person_block_path(community, membership_of(ben, community)) }
  end

  it "does the same the other way round" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(community, "Cleo", "Marsh")
    shared = community_memory(community, cleo, body: "The regatta, in the rain.")
    person_in(community, "Pat", "Lind", :admin)
    freeze_time

    blocked_silently(ben, ana, community:, shared:) { post workspace_person_block_path(community, membership_of(ana, community)) }
  end

  it "does the same for a block in every community they share" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(community, "Cleo", "Marsh")
    shared = community_memory(community, cleo, body: "The regatta, in the rain.")
    person_in(community, "Pat", "Lind", :admin)
    freeze_time

    blocked_silently(ana, ben, community:, shared:) do
      post workspace_person_block_path(community, membership_of(ben, community)), params: { block: { everywhere: "1" } }
    end
  end

  it "leaves the blocked person's pages as they were after the blocker tells the admins" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(community, "Cleo", "Marsh")
    shared = community_memory(community, cleo, body: "The regatta, in the rain.")
    person_in(community, "Pat", "Lind", :admin)
    freeze_time

    Block.create!(workspace: community, blocker: ana, blocked: ben)
    before = pages_of(ben, ana, shared:, community:)

    reset!
    sign_in(ana)
    post workspace_person_block_report_path(community, membership_of(ben, community)), params: { block_report: { reason: "harassment" } }
    expect(BlockReport.count).to eq(1)

    expect(changed_lines(before, pages_of(ben, ana, shared:, community:))).to be_empty
  end

  it "leaves them as they were when the blocker widens, narrows and lifts it in Settings" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(community, "Cleo", "Marsh")
    shared = community_memory(community, cleo, body: "The regatta, in the rain.")
    person_in(community, "Pat", "Lind", :admin)
    freeze_time

    block = Block.create!(workspace: community, blocker: ana, blocked: ben)
    blocked_silently(ana, ben, community:, shared:) do
      patch settings_block_path(block), params: { block: { everywhere: "1" } }
      patch settings_block_path(block), params: { block: { everywhere: "0" } }
    end
    blocked_silently(ana, ben, community:, shared:) { delete settings_block_path(block) }
  end
end
