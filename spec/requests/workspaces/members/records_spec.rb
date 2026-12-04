require "rails_helper"

# An admin's view of one member: their moderation record, routed like the queue; their preset; removing them for
# cause; and clearing what they posted afterwards. /docs/developer/moderation
RSpec.describe "A member's record", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:pat) { person_in(community, "Pat", "Lind", :admin) }
  let(:sam) { person_in(community, "Sam", "Hale", :admin) }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }
  let(:ana_here) { membership_of(ana, community) }

  before { sam }

  it "lists the flags against what they posted, upheld requests and block reports, each linking to its page" do
    memory = community_memory(community, ana, body: "The regatta.")
    flag = Flag.create!(flaggable: memory, flagger: ben, reason: "x")
    request = RemovalRequest.create!(memory_resource: memory.resources.first, requester: ben, recipients: "admins", reason: "x")
    request.decide!("changed", by: sam)
    report = Block.create!(workspace: community, blocker: ben, blocked: ana).report!(reason: "other")
    sign_in(pat)

    get workspace_member_record_path(community, ana_here)

    expect(response).to have_http_status(:ok)
    hrefs = parsed_page.css("[data-history] a").map { |link| link["href"] }
    expect(hrefs).to eq([ workspace_moderation_flag_path(community, flag), workspace_moderation_removal_request_path(community, request),
      workspace_moderation_block_report_path(community, report) ])
  end

  it "leaves out what they posted anonymously" do
    Flag.create!(flaggable: community_memory(community, ana, body: "The boathouse.", anonymous: true), flagger: ben, reason: "x")
    sign_in(pat)

    get workspace_member_record_path(community, ana_here)

    expect(parsed_page.at_css("[data-history-empty]")).to be_present
  end

  it "is never an admin's own, and closed to members" do
    sign_in(pat)
    get workspace_member_record_path(community, membership_of(pat, community))
    expect_refused(community)

    sign_in(ben)
    get workspace_member_record_path(community, ana_here)
    expect_refused(community)
  end

  it "moves them to another preset, logged for the admins" do
    sign_in(pat)

    patch workspace_member_preset_path(community, ana_here), params: { membership: { preset: "reader" } }

    expect(response).to redirect_to(workspace_member_record_path(community, ana_here))
    expect(flash[:notice]).to eq(I18n.t("workspaces.members.presets.update.changed", name: "Ana Ruiz", preset: "Reader"))
    expect(ana_here.reload.preset).to eq("reader")
    expect(ActivityLog.where(trackable: ana_here, action: "membership.updated", visibility: "admin")).to exist
  end

  it "refuses a preset that isn't one" do
    sign_in(pat)

    patch workspace_member_preset_path(community, ana_here), params: { membership: { preset: "owner" } }

    expect(flash[:alert]).to eq(I18n.t("workspaces.members.presets.update.unknown"))
    expect(ana_here.reload.preset).not_to eq("owner")
  end

  describe "removing for cause" do
    it "asks for a reason, then removes them, keeping the reason for the admins" do
      sign_in(pat)

      post workspace_member_removal_for_cause_path(community, ana_here), params: { removal: { removal_reason: "  " } }
      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("[data-slot=error-summary]")).to be_present
      expect(ana_here.reload).to be_kept

      post workspace_member_removal_for_cause_path(community, ana_here), params: { removal: { removal_reason: "Threats to Ben." } }
      expect(response).to redirect_to(workspace_member_record_path(community, ana_here))
      expect(flash[:notice]).to eq(I18n.t("workspaces.members.removal_for_causes.create.removed", name: "Ana Ruiz"))
      expect(ana_here.reload).to have_attributes(departure: "removed_for_cause", discarded_at: be_present)
      expect(ActivityLog.where(action: "membership.removed_for_cause").sole.metadata["reason"]).to eq("Threats to Ben.")
    end

    it "then clears everything they posted here, anonymous memories too" do
      named = community_memory(community, ana, body: "Named.")
      anonymous = community_memory(community, ana, body: "Unnamed.", anonymous: true)
      ana_here.remove_for_cause!(by: sam, reason: "x")
      sign_in(pat)

      get workspace_member_record_path(community, ana_here)
      expect(parsed_page.at_css("a[href='#{new_workspace_member_memory_clearing_path(community, ana_here)}']")).to be_present
      get new_workspace_member_memory_clearing_path(community, ana_here)
      expect(response.body).not_to include("Unnamed.")

      post workspace_member_memory_clearing_path(community, ana_here)

      expect(flash[:notice]).to eq(I18n.t("workspaces.members.memory_clearings.create.cleared", name: "Ana Ruiz"))
      expect([ named.reload, anonymous.reload ].map(&:discarded_at)).to all(be_present)
      expect(ActivityLog.where(action: "membership.memories_cleared")).to exist
    end

    it "refuses clearing before a removal for cause, and removing an admin's own place" do
      sign_in(pat)

      post workspace_member_memory_clearing_path(community, ana_here)
      expect_refused(community)

      post workspace_member_removal_for_cause_path(community, membership_of(pat, community)), params: { removal: { removal_reason: "x" } }
      expect_refused(community)
      expect(membership_of(pat, community)).to be_kept
    end
  end

  it "finds nobody for a membership elsewhere or an id that never was" do
    elsewhere = member_in(create(:workspace))
    sign_in(pat)

    answers = [ elsewhere.memberships.first.id, Membership.maximum(:id) + 1 ].map { |id| answer_of(workspace_member_record_path(community, id)) }

    expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
  end

  it "links each member's record from the People screen, never the admin's own" do
    ana
    sign_in(pat)

    get workspace_members_path(community)

    expect(parsed_page.at_css("a[href='#{workspace_member_record_path(community, ana_here)}']")).to be_present
    expect(parsed_page.at_css("a[href='#{workspace_member_record_path(community, membership_of(pat, community))}']")).to be_nil
  end
end
