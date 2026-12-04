require "rails_helper"

# What admins did, for the admins: answers, hides, reveals, removals, role and preset changes, archiving. Moderation
# rows are routed like their items; leaving on one's own isn't an admin's act. /docs/developer/moderation
RSpec.describe "The audit log", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:pat) { person_in(community, "Pat", "Lind", :admin) }
  let(:sam) { person_in(community, "Sam", "Hale", :admin) }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }

  def sentences = parsed_page.css("[data-audit-entry] > p:first-child").map { |line| line.text.squish }

  before { sam }

  it "says who answered, hid and revealed, newest first, linking each item" do
    memory = community_memory(community, ana, body: "The regatta.")
    flag = Flag.create!(flaggable: memory, flagger: ben, reason: "x")
    travel_to(1.hour.ago) { flag.hide_now!(by: sam) }
    flag.resolve!("removed", by: sam)
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(sentences).to eq([
      I18n.t("workspaces.audit_logs.show.actions.flag_resolved", who: "Sam Hale", outcome: "removed"),
      I18n.t("workspaces.audit_logs.show.actions.flag_hidden", who: "Sam Hale")
    ])
    expect(parsed_page.css("[data-audit-entry] a").map { |link| link["href"] }.uniq).to eq([ workspace_moderation_flag_path(community, flag) ])
  end

  it "shows a reveal with its reason, never whose memory it was" do
    anonymous = community_memory(community, ana, body: "The boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "x")
    anonymous.reveal_author_to!(sam, reason: "To ask them to change it.", through: flag)
    sign_in(pat)

    get workspace_audit_log_path(community)

    entry = parsed_page.at_css("[data-audit-entry='author_reveal.created']")
    expect(entry.text).to include("Sam Hale", "To ask them to change it.")
    expect(entry.text).not_to include("Ana Ruiz")
  end

  it "shows preset changes and removals for cause with their reason; not someone leaving" do
    ana_here = membership_of(ana, community)
    sign_in(ben)
    delete workspace_member_path(community, membership_of(ben, community))
    sign_in(sam)
    patch workspace_member_preset_path(community, ana_here), params: { membership: { preset: "reader" } }
    post workspace_member_removal_for_cause_path(community, ana_here), params: { removal: { removal_reason: "Threats to Ben." } }
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(sentences).to include(
      I18n.t("workspaces.audit_logs.show.actions.preset_changed", who: "Sam Hale", name: "Ana Ruiz", preset: "Reader"),
      I18n.t("workspaces.audit_logs.show.actions.membership_removed_for_cause", who: "Sam Hale", name: "Ana Ruiz")
    )
    expect(parsed_page.at_css("[data-audit-reason]").text).to include("Threats to Ben.")
    expect(response.body).not_to include("Ben Okafor")
  end

  it "leaves out what was done about an item routed past the reader" do
    Block.create!(workspace: community, blocker: ben, blocked: pat)
    Flag.create!(flaggable: community_memory(community, ana, body: "x"), flagger: ben, reason: "x").resolve!("kept", by: sam)
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(parsed_page.css("[data-audit-entry]")).to be_empty
    expect(parsed_page.at_css("[data-audit-empty]")).to be_present
  end

  it "lists archiving and restoring, not other changes to the community" do
    [ { "archived_at" => [ nil, 1.day.ago.iso8601 ] }, { "name" => [ "Lakeside", "Lakeside School" ] } ].each do |changes|
      ActivityLog.create!(action: "workspace.updated", actor: sam, trackable: community, workspace: community, metadata: { "changes" => changes })
    end
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(sentences).to eq([ I18n.t("workspaces.audit_logs.show.actions.archived", who: "Sam Hale") ])
  end

  it "is for admins only" do
    sign_in(ben)

    get workspace_audit_log_path(community)

    expect_refused(community)
  end
end
