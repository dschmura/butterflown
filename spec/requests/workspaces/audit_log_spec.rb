require "rails_helper"

# What admins did, for the admins: answers, hides, reveals, removals, role and preset changes, archiving. Moderation
# rows are routed like their items; leaving on one's own isn't an admin's act. /docs/developer/moderation
RSpec.describe "The audit log", type: :request, community_members: true, taking_part: true do
  def sentences = parsed_page.css("[data-audit-entry] > p:first-child").map { |line| line.text.squish }

  it "says who answered, hid and revealed, newest first under each day, linking each item" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    flag = flag_on(memory, by: ben)
    travel_to(now - 1.day)
    flag.hide_now!(by: sam)
    travel_to(now)
    flag.resolve!("removed", by: sam)
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(sentences).to eq([
      I18n.t("workspaces.audit_logs.show.actions.flag_resolved", who: "Sam Hale", outcome: "removed"),
      I18n.t("workspaces.audit_logs.show.actions.flag_hidden", who: "Sam Hale")
    ])
    expect(parsed_page.css("[data-audit-entry] a").map { |link| link["href"] }.uniq).to eq([ workspace_moderation_flag_path(community, flag) ])
    expect(parsed_page.css("[data-audit-day]").map { |day| day["data-audit-day"] }).to eq(%w[2026-12-02 2026-12-01])
    expect(parsed_page.css("[data-audit-entry] [aria-hidden=true]").map(&:text)).to all(eq("·"))
  end

  it "keeps a member's removal and its reason from an admin with a block either way with them" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    Block.create!(workspace: community, blocker: ana, blocked: pat)
    sign_in(sam)
    post workspace_member_removal_for_cause_path(community, membership_of(ana, community)), params: { removal: { removal_reason: "Threats to Ben." } }
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(response.body).not_to include("Threats to Ben.", "Ana Ruiz")
  end

  it "always shows an admin the changes to their own place" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    sign_in(sam)
    patch workspace_member_path(community, membership_of(pat, community)), params: { membership: { role_id: Role.system_default!("member").id } }
    patch workspace_member_path(community, membership_of(pat, community)), params: { membership: { role_id: Role.system_default!("admin").id } }
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(sentences).to include(I18n.t("workspaces.audit_logs.show.actions.role_changed", who: "Sam Hale", name: "Pat Lind", from: "Admin", to: "Member"))
  end

  it "reads on past a batch of rows routed past the reader to fill the page" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    stub_const("Moderation::AuditLog::BATCH", 2)
    flag_on(community_memory(community, person_in(community, "Cleo", "Marsh"), body: "The choir."), by: ben).hide_now!(by: sam)
    travel_to(now + 1.minute)
    Block.create!(workspace: community, blocker: ana, blocked: pat)
    3.times { |n| flag_on(community_memory(community, ana, body: "Year #{n}."), by: ben).hide_now!(by: sam) }
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(parsed_page.css("[data-audit-entry]").size).to eq(1)
  end

  it "pages through older entries a page at a time, never saying how many there are" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    flags = Array.new(Moderation::AuditLog::PAGE + 1) do |n|
      travel_to(now - n.minutes)
      flag_on(community_memory(community, ana, body: "Year #{n}."), by: ben).tap { |flag| flag.hide_now!(by: sam) }
    end
    travel_to(now)
    sign_in(pat)

    get workspace_audit_log_path(community)
    expect(parsed_page.css("[data-audit-entry]").size).to eq(Moderation::AuditLog::PAGE)
    older = parsed_page.at_css("[data-audit-older]")["href"]

    get older
    expect(parsed_page.css("[data-audit-entry] a").map { |link| link["href"] }).to eq([ workspace_moderation_flag_path(community, flags.last) ])
    expect(parsed_page.at_css("[data-audit-older]")).to be_nil
  end

  it "reads the same number of queries for a few rows of each kind as for many" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    make = lambda do |count|
      count.times do |n|
        flag_on(community_memory(community, ana, body: "Year #{n}."), by: ben).hide_now!(by: sam)
        member = membership_of(person_in(community, "M#{n}", "Lane"), community)
        sign_in(sam)
        patch workspace_member_preset_path(community, member), params: { membership: { preset: "reader" } }
        ActivityLog.create!(action: "workspace.updated", actor: sam, trackable: community, workspace: community,
          metadata: { "changes" => { "archived_at" => [ nil, Time.current.iso8601 ] } })
      end
    end
    make.(1)
    sign_in(pat)
    few = selects_for(workspace_audit_log_path(community))
    make.(4)
    sign_in(pat)
    many = selects_for(workspace_audit_log_path(community))

    expect(many).to eq(few)
  end

  it "shows a reveal with its reason, never whose memory it was" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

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
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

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
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    Block.create!(workspace: community, blocker: ben, blocked: pat)
    Flag.create!(flaggable: community_memory(community, ana, body: "x"), flagger: ben, reason: "x").resolve!("kept", by: sam)
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(parsed_page.css("[data-audit-entry]")).to be_empty
    expect(parsed_page.at_css("[data-audit-empty]")).to be_present
  end

  it "lists archiving and restoring, not other changes to the community" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    [ { "archived_at" => [ nil, 1.day.ago.iso8601 ] }, { "name" => [ "Lakeside", "Lakeside School" ] } ].each do |changes|
      ActivityLog.create!(action: "workspace.updated", actor: sam, trackable: community, workspace: community, metadata: { "changes" => changes })
    end
    sign_in(pat)

    get workspace_audit_log_path(community)

    expect(sentences).to eq([ I18n.t("workspaces.audit_logs.show.actions.archived", who: "Sam Hale") ])
  end

  it "is for admins only" do
    community = lakeside
    person_in(community, "Sam", "Hale", :admin)
    ben = person_in(community, "Ben", "Okafor")
    now = Time.zone.local(2026, 12, 2, 10)
    travel_to(now)

    sign_in(ben)

    get workspace_audit_log_path(community)

    expect_refused_on_community_page(community)
  end
end
