require "rails_helper"

# Every route and verb the admins' screens add, tried by everyone who isn't an admin: one answer each, nothing changed.
# /docs/developer/moderation
RSpec.describe "Who reaches the admins' screens", type: :request, community_members: true, taking_part: true do
  include_context "with a moderation cast"

  let(:anonymous) { community_memory(community, ana, body: "The boathouse.", anonymous: true) }
  let(:flag) { flag_on(anonymous, by: ben) }
  let(:request) { RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: person_in(community, "Cleo", "Marsh"), reason: "x") }
  let(:report) { Block.create!(workspace: community, blocker: ben, blocked: ana).report!(reason: "harassment") }
  let(:ana_here) { membership_of(ana, community) }

  let(:every_route) do
    [
      -> { get workspace_moderation_path(community) },
      -> { get workspace_audit_log_path(community) },
      -> { get workspace_moderation_flag_path(community, flag) },
      -> { post workspace_moderation_flag_resolution_path(community, flag), params: { outcome: "removed" } },
      -> { post workspace_moderation_flag_hide_path(community, flag) },
      -> { get new_workspace_moderation_flag_reveal_path(community, flag) },
      -> { post workspace_moderation_flag_reveal_path(community, flag), params: { author_reveal: { reason: "x" } } },
      -> { get workspace_moderation_removal_request_path(community, request) },
      -> { post workspace_moderation_removal_request_decision_path(community, request), params: { outcome: "removed" } },
      -> { post workspace_moderation_removal_request_hide_path(community, request) },
      -> { get new_workspace_moderation_removal_request_relay_path(community, request) },
      -> { post workspace_moderation_removal_request_relay_path(community, request) },
      -> { get new_workspace_moderation_removal_request_reveal_path(community, request) },
      -> { post workspace_moderation_removal_request_reveal_path(community, request), params: { author_reveal: { reason: "x" } } },
      -> { get workspace_moderation_block_report_path(community, report) },
      -> { post workspace_moderation_block_report_resolution_path(community, report) },
      -> { get workspace_member_record_path(community, ana_here) },
      -> { patch workspace_member_preset_path(community, ana_here), params: { membership: { preset: "reader" } } },
      -> { get new_workspace_member_removal_for_cause_path(community, ana_here) },
      -> { post workspace_member_removal_for_cause_path(community, ana_here), params: { removal: { removal_reason: "x" } } },
      -> { get new_workspace_member_memory_clearing_path(community, ana_here) },
      -> { post workspace_member_memory_clearing_path(community, ana_here), params: { clearing: { understood: "1" } } },
      -> { get new_workspace_direct_hide_path(community, flaggable_type: "Memory", flaggable_id: memory.id) },
      -> { post workspace_direct_hides_path(community), params: { flag: { flaggable_type: "Memory", flaggable_id: memory.id, reason: "x" } } }
    ]
  end

  let(:moderation_state) do
    [ Flag.where(resolved_at: nil).count, Flag.where.not(hid_at: nil).count, RemovalRequest.where(decided_at: nil).count,
      RemovalRequest.where.not(relayed_at: nil).count, BlockReport.where(resolved_at: nil).count, AuthorReveal.count,
      ana_here.reload.attributes.slice("preset", "discarded_at", "departure"), Memory.kept.count ]
  end

  before { [ flag, request, report ] }

  it_behaves_like "closed to everyone but the admins", :every_route, :moderation_state

  it "lets the owner, as an admin, open the queue and the log, and never their own record" do
    owner = person_in(community, "Lee", "Park", :owner)
    sign_in(owner)

    get workspace_moderation_path(community)
    expect(response).to have_http_status(:ok)
    get workspace_audit_log_path(community)
    expect(response).to have_http_status(:ok)

    get workspace_member_record_path(community, membership_of(owner, community))
    expect_refused(community)
  end
end
