require "rails_helper"

# After blocking, the blocker is asked whether the admins should know. Only a yes stores a reason.
# /docs/developer/blocks, /docs/developer/moderation
RSpec.describe "Telling the admins about a block", type: :request, community_members: true, taking_part: true do
  def send_report(ben_here:, community:, **fields) = post(workspace_person_block_report_path(community, ben_here), params: { block_report: fields })

  it "says they blocked them first, then asks, saying they never have to and that a report carries their name" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    get new_workspace_person_block_report_path(community, ben_here)

    header = parsed_page.at_css("[data-blocked-line]").parent
    expect(parsed_page.at_css("[data-blocked-line] + h1")).to be_present
    expect(header.at_css("[data-blocked-line]").text.squish).to eq(I18n.t("workspaces.people.block_reports.new.blocked", name: "Ben Okafor"))
    text = header.text.squish
    expect(text).to include(I18n.t("workspaces.people.block_reports.new.lede"))
    expect(text).to include(I18n.t("workspaces.people.block_reports.new.name_shown"))
    expect(parsed_page.at_css("fieldset legend").text.squish).to start_with(I18n.t("workspaces.people.block_reports.new.reason", name: "Ben Okafor"))
    expect(parsed_page.css("input[type=radio][name='block_report[reason]']").map { |input| input["value"] }).to eq(BlockReport::REASONS)
  end

  it "offers sending and declining as two buttons of the same weight in the one form" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    get new_workspace_person_block_report_path(community, ben_here)

    buttons = parsed_page.css("form button[type=submit][name=decision]")
    expect(buttons.map { |button| [ button["value"], button.text.squish ] }).to eq([
      [ "send", I18n.t("workspaces.people.block_reports.new.submit") ],
      [ "decline", I18n.t("workspaces.people.block_reports.new.decline") ]
    ])
    expect(buttons.map { |button| button["class"] }.uniq.size).to eq(1)
  end

  it "stores nothing when they decline, whatever the form held, and says so" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    post workspace_person_block_report_path(community, ben_here),
      params: { decision: "decline", block_report: { reason: "harassment", note: "Keeps writing." } }

    expect(BlockReport.count).to eq(0)
    expect(response).to redirect_to(workspace_person_path(community, ben_here))
    expect(flash[:notice]).to eq(I18n.t("workspaces.people.block_reports.create.declined"))
  end

  it "sends the report to the admins with the reason and note, and the blocker's name" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    post workspace_person_block_report_path(community, ben_here),
      params: { decision: "send", block_report: { reason: "unwanted_contact", note: "Keeps writing to me." } }

    report = BlockReport.sole
    expect([ report.workspace, report.reporter, report.reported, report.reason, report.note ])
      .to eq([ community, viewer, ben, "unwanted_contact", "Keeps writing to me." ])
    expect(response).to redirect_to(workspace_person_path(community, ben_here))
    expect(flash[:notice]).to eq(I18n.t("workspaces.people.block_reports.create.sent", name: "Ben Okafor"))
  end

  it "covers a block made for every community, from another one" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    block_in_every_community(viewer, ben)
    sign_in(viewer)

    send_report(reason: "harassment", ben_here:, community:)

    expect(BlockReport.sole.workspace).to eq(community)
  end

  it "asks again for a reason when none is chosen, keeping the note, the error linked to the first reason" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    send_report(note: "Keeps writing.", ben_here:, community:)

    expect(response).to have_http_status(:unprocessable_content)
    summary = parsed_page.at_css("[data-slot='error-summary']")
    expect(summary.at_css("a[href='#block_report_reason_#{BlockReport::REASONS.first}']").text.squish)
      .to eq(I18n.t("activerecord.errors.models.block_report.attributes.reason.inclusion"))
    expect(parsed_page.at_css("textarea[name='block_report[note]']").text.strip).to eq("Keeps writing.")
    expect(BlockReport.count).to eq(0)
  end

  it "keeps a note to a sensible length" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    send_report(reason: "other", note: "a" * (BlockReport::NOTE_LIMIT + 1), ben_here:, community:)

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.text).to include(I18n.t("activerecord.errors.models.block_report.attributes.note.too_long", count: BlockReport::NOTE_LIMIT))
    expect(BlockReport.count).to eq(0)
  end

  it "keeps one open report about a person: a second says the admins already have it" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)
    send_report(reason: "harassment", ben_here:, community:)

    get new_workspace_person_block_report_path(community, ben_here)

    expect(response).to redirect_to(workspace_person_path(community, ben_here))
    expect(flash[:notice]).to eq(I18n.t("workspaces.people.block_reports.already", name: "Ben Okafor"))
    send_report(reason: "other", ben_here:, community:)
    expect(BlockReport.count).to eq(1)
  end

  it "answers two reports arriving together the same way, the database keeping one" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    BlockReport.create!(workspace: community, reporter: viewer, reported: ben, reason: "harassment")
    allow(BlockReport).to receive(:open).and_return(BlockReport.none)
    sign_in(viewer)

    send_report(reason: "other", ben_here:, community:)

    expect(response).to redirect_to(workspace_person_path(community, ben_here))
    expect(flash[:notice]).to eq(I18n.t("workspaces.people.block_reports.already", name: "Ben Okafor"))
    expect(BlockReport.count).to eq(1)
  end

  it "answers no block, someone else's block, yourself and an unknown person alike: not found" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    ben_here = membership_of(ben, community)
    person_in(community, "Pat", "Lind", :admin)

    cleo = person_in(community, "Cleo", "Marsh")
    Block.create!(workspace: community, blocker: cleo, blocked: ben)
    sign_in(viewer)

    answers = [ ben_here.id, membership_of(viewer, community).id, 999_999 ].flat_map do |id|
      [ answer_of(new_workspace_person_block_report_path(community, id)),
        answer_of { post workspace_person_block_report_path(community, id), params: { block_report: { reason: "other" } } } ]
    end

    expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
    expect(BlockReport.count).to eq(0)
  end

  it "keeps reports to a sensible number an hour" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    person_in(community, "Pat", "Lind", :admin)

    with_real_rate_limits
    sign_in(viewer)
    people = Array.new(Workspaces::People::BlockReportsController::REPORTS_AN_HOUR + 1) do |i|
      person = person_in(community, "Sam", "Ito #{i}")
      Block.create!(workspace: community, blocker: viewer, blocked: person)
      membership_of(person, community)
    end

    people.each { |person| post workspace_person_block_report_path(community, person), params: { block_report: { reason: "other" } } }

    expect(BlockReport.count).to eq(Workspaces::People::BlockReportsController::REPORTS_AN_HOUR)
    expect(flash[:alert]).to eq(I18n.t("workspaces.people.block_reports.rate_limited"))
  end
end
