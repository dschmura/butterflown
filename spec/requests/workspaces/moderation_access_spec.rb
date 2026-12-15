require "rails_helper"

# Every route and verb the admins' screens add, tried by everyone who isn't an admin: one answer each, nothing changed.
# /docs/developer/moderation
RSpec.describe "Who reaches the admins' screens", type: :request, community_members: true, taking_part: true do
  it "answers a guest, a member, a coordinator alike on every route, the signed-out with the sign-in, changing nothing" do
    community = lakeside
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")
    anonymous = community_memory(community, ana, body: "The boathouse.", anonymous: true)
    flag = flag_on(anonymous, by: ben)
    request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: person_in(community, "Cleo", "Marsh"), reason: "x")
    report = Block.create!(workspace: community, blocker: ben, blocked: ana).report!(reason: "harassment")
    ana_here = membership_of(ana, community)
    every_route = [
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
    moderation_state = lambda do
      [ Flag.where(resolved_at: nil).count, Flag.where.not(hid_at: nil).count, RemovalRequest.where(decided_at: nil).count,
        RemovalRequest.where.not(relayed_at: nil).count, BlockReport.where(resolved_at: nil).count, AuthorReveal.count,
        ana_here.reload.attributes.slice("preset", "discarded_at", "departure"), Memory.kept.count ]
    end

    expect_closed_to_everyone_but_the_admins(community, member: ben, requests: every_route, state: moderation_state)
  end

  it "lets the owner, as an admin, open the queue and the log, and never their own record" do
    community = lakeside
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "The boathouse.", anonymous: true)
    flag_on(anonymous, by: ben)
    RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: person_in(community, "Cleo", "Marsh"), reason: "x")
    Block.create!(workspace: community, blocker: ben, blocked: ana).report!(reason: "harassment")

    owner = person_in(community, "Lee", "Park", :owner)
    sign_in(owner)

    get workspace_moderation_path(community)
    expect(response).to have_http_status(:ok)
    get workspace_audit_log_path(community)
    expect(response).to have_http_status(:ok)

    get workspace_member_record_path(community, membership_of(owner, community))
    expect_refused_on_community_page(community)
  end
end
