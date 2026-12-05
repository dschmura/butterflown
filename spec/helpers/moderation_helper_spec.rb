require "rails_helper"

# The audit log's sentences, built from what each row holds; every key a row can name exists.
RSpec.describe ModerationHelper, type: :helper, community_members: true do
  def row(action, metadata = {}, trackable:, actor:, community:)
    ActivityLog.new(action: action, metadata: metadata, actor: actor, actor_name: actor&.full_name, trackable: trackable, workspace: community)
  end

  it "has a sentence for every action the log can hold and a word for every outcome and preset" do
    community = create(:workspace, name: "Lakeside School")
    Current.workspace = community

    actions = %w[request_decided request_answered_by_author removal_request_hidden removal_request_relayed removal_request_escalated
      request_escalated_by_clock flag_resolved flag_hidden block_report_resolved author_reveal_created operator_intervention_created
      settled_by_deletion membership_removed_for_cause membership_memories_cleared role_changed preset_changed removed reactivated
      archived restored]
    keys = actions.map { |action| "workspaces.audit_logs.show.actions.#{action}" } +
      %w[removed changed kept].map { |outcome| "workspaces.audit_logs.show.outcomes.#{outcome}" } +
      Membership::Preset::PRESETS.map { |preset| "workspaces.members.records.show.presets.#{preset}.name" }

    expect(keys.reject { |key| I18n.exists?(key) }).to be_empty
  end

  it "names the outcome of an answer, the author's own answer, a deletion's settling and the clock's escalation" do
    community = create(:workspace, name: "Lakeside School")
    sam = create(:user, first_name: "Sam", last_name: "Hale")
    Current.workspace = community

    expect(helper.audit_sentence(row("flag.resolved", { "outcome" => "removed" }, trackable: community, actor: sam, community:))).to eq("Sam Hale answered a flag: removed.")
    expect(helper.audit_sentence(row("removal_request.decided", { "outcome" => "kept", "answered_by" => "the author" }, actor: nil, trackable: community, community:)))
      .to eq(I18n.t("workspaces.audit_logs.show.actions.request_answered_by_author", outcome: "kept"))
    expect(helper.audit_sentence(row("flag.resolved", { "outcome" => "removed", "settled_by" => "purge" }, actor: nil, trackable: community, community:)))
      .to eq(I18n.t("workspaces.audit_logs.show.actions.settled_by_deletion"))
    expect(helper.audit_sentence(row("removal_request.escalated", {}, actor: nil, trackable: community, community:)))
      .to eq(I18n.t("workspaces.audit_logs.show.actions.request_escalated_by_clock"))
    expect(helper.audit_sentence(row("removal_request.escalated", trackable: community, actor: sam, community:))).to eq("Sam Hale took a removal request to the admins.")
  end

  it "says what changed about a member: role by its name, preset, removal and return" do
    community = create(:workspace, name: "Lakeside School")
    sam = create(:user, first_name: "Sam", last_name: "Hale")
    Current.workspace = community

    ana = create(:membership, workspace: community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    Role.system_default!("admin")

    expect(helper.audit_sentence(row("membership.updated", { "changes" => { "role" => %w[member admin] } }, trackable: ana, actor: sam, community:)))
      .to eq("Sam Hale changed Ana Ruiz's role from Member to Admin.")
    expect(helper.audit_sentence(row("membership.updated", { "changes" => { "preset" => %w[contributor reader] } }, trackable: ana, actor: sam, community:)))
      .to eq("Sam Hale made Ana Ruiz a Reader.")
    expect(helper.audit_sentence(row("membership.updated", { "changes" => { "discarded_at" => [ nil, Time.current.iso8601 ] } }, trackable: ana, actor: sam, community:)))
      .to eq("Sam Hale removed Ana Ruiz.")
    expect(helper.audit_sentence(row("membership.updated", { "changes" => { "discarded_at" => [ Time.current.iso8601, nil ] } }, trackable: ana, actor: sam, community:)))
      .to eq("Sam Hale brought Ana Ruiz back.")
  end

  it "says when the community was archived or restored" do
    community = create(:workspace, name: "Lakeside School")
    sam = create(:user, first_name: "Sam", last_name: "Hale")
    Current.workspace = community

    expect(helper.audit_sentence(row("workspace.updated", { "changes" => { "archived_at" => [ nil, Time.current.iso8601 ] } }, trackable: community, actor: sam, community:)))
      .to eq("Sam Hale archived the community.")
    expect(helper.audit_sentence(row("workspace.updated", { "changes" => { "archived_at" => [ Time.current.iso8601, nil ] } }, trackable: community, actor: sam, community:)))
      .to eq("Sam Hale restored the community.")
  end

  it "never names the author of an anonymous item" do
    community = create(:workspace, name: "Lakeside School")
    sam = create(:user, first_name: "Sam", last_name: "Hale")
    Current.workspace = community

    expect(helper.moderation_whose(nil)).to eq(I18n.t("workspaces.moderations.whose.anonymous"))
    expect(helper.moderation_whose(sam)).to eq("Sam Hale's")
  end
end
