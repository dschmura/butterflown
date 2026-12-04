require "rails_helper"

# Each moderation item's page and what its handlers may do there: answer it, hide what it is about at once, pass a
# request to an anonymous author. Routed as the queue routes it. /docs/developer/moderation
RSpec.describe "Handling a moderation item", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:pat) { person_in(community, "Pat", "Lind", :admin) }
  let(:sam) { person_in(community, "Sam", "Hale", :admin) }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }
  let(:memory) { community_memory(community, ana, body: "The regatta, the year it rained.") }
  let(:words) { memory.resources.first }

  def admin_request(**attrs) = RemovalRequest.create!(memory_resource: words, requester: ben, recipients: "admins", reason: "It names my brother.", **attrs)

  before { sam }

  describe "a removal request's page" do
    it "shows what it is about, the reason and who asked, to an admin handling it" do
      request = admin_request
      sign_in(pat)

      get workspace_moderation_removal_request_path(community, request)

      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("[data-subject-words]").text).to include("The regatta, the year it rained.")
      expect(parsed_page.at_css("[data-reason]").text.squish).to eq("It names my brother.")
      expect(parsed_page.at_css("[data-raised-by]").text.squish).to eq(I18n.t("workspaces.moderation.removal_requests.show.asked_by", name: "Ben Okafor"))
      expect(parsed_page.css("input[name=outcome]").map { |input| input["value"] }).to eq(%w[removed changed kept])
    end

    it "shows what it is about even when the admin can't otherwise see the memory" do
      private_memory = community_memory(community, ana, body: "Only Ben and me.", visibility: "specific_people", person_ids: [ ben.id ])
      request = RemovalRequest.create!(memory_resource: private_memory.resources.first, requester: ben, recipients: "admins", reason: "x")
      sign_in(pat)

      get workspace_moderation_removal_request_path(community, request)

      expect(parsed_page.at_css("[data-subject-words]").text).to include("Only Ben and me.")
    end

    it "shows the admin it is about what it is, but not why or who asked, and nothing to answer" do
      own = community_memory(community, pat, body: "My own year.")
      request = RemovalRequest.create!(memory_resource: own.resources.first, requester: ben, recipients: "admins", reason: "It names my brother.")
      sign_in(pat)

      get workspace_moderation_removal_request_path(community, request)

      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("[data-not-yours]")).to be_present
      expect(response.body).not_to include("It names my brother.", "Ben Okafor")
      expect(parsed_page.at_css("[data-outcome-form]")).to be_nil
    end

    it "is not found by an admin it is routed past, the same as an id that never was or a request to the author" do
      Block.create!(workspace: community, blocker: ben, blocked: pat)
      routed_past = admin_request
      to_author = RemovalRequest.create!(memory_resource: memory.resources.first, requester: person_in(community, "Cleo", "Marsh"),
        recipients: "author", reason: "x")
      sign_in(pat)

      answers = [ routed_past.id, to_author.id, RemovalRequest.maximum(:id) + 1 ].map do |id|
        answer_of(workspace_moderation_removal_request_path(community, id))
      end

      expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
    end

    it "is not found from another community, whatever the admin is there" do
      request = admin_request
      elsewhere = create(:workspace)
      create(:membership, :admin, workspace: elsewhere, user: pat)
      sign_in(pat)

      get workspace_moderation_removal_request_path(elsewhere, request)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    end
  end

  it "is not found by an admin whose own words a request sent only to them is about" do
    own = community_memory(community, pat, body: "My own year.")
    request = RemovalRequest.create!(memory_resource: own.resources.first, requester: ben, recipients: "author", reason: "x")
    sign_in(pat)

    expect(answer_of(workspace_moderation_removal_request_path(community, request))).to eq([ 302, root_url, I18n.t("errors.not_found") ])
  end

  describe "answering a request" do
    it "records the answer and the audit row, and hides what was removed" do
      request = admin_request
      sign_in(pat)

      post workspace_moderation_removal_request_decision_path(community, request), params: { outcome: "removed" }

      expect(response).to redirect_to(workspace_moderation_path(community))
      expect(flash[:notice]).to eq(I18n.t("workspaces.moderation.answered", outcome: "removed"))
      expect(request.reload).to have_attributes(outcome: "removed", decided_by: pat)
      expect(words.reload.hidden_at).to be_present
      expect(ActivityLog.where(trackable: request, action: "removal_request.decided").sole.actor).to eq(pat)
    end

    it "asks again without an answer, keeping the request open" do
      request = admin_request
      sign_in(pat)

      post workspace_moderation_removal_request_decision_path(community, request), params: { outcome: "gone" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("#outcome-error").text.squish).to eq(I18n.t("workspaces.moderation.outcome.missing"))
      expect(request.reload).to be_open
    end

    it "says someone else answered first when it is already closed" do
      request = admin_request
      request.decide!("kept", by: sam)
      sign_in(pat)

      post workspace_moderation_removal_request_decision_path(community, request), params: { outcome: "removed" }

      expect(flash[:alert]).to eq(I18n.t("workspaces.moderation.already"))
      expect(request.reload.outcome).to eq("kept")
    end

    it "refuses the admin it is about" do
      own = community_memory(community, pat, body: "My own year.")
      request = RemovalRequest.create!(memory_resource: own.resources.first, requester: ben, recipients: "admins", reason: "x")
      sign_in(pat)

      post workspace_moderation_removal_request_decision_path(community, request), params: { outcome: "kept" }

      expect_refused(community)
      expect(request.reload).to be_open
    end

    it "hides at once, and passes a request about an anonymous memory to its author" do
      anonymous = community_memory(community, ana, body: "The boathouse.", anonymous: true)
      request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: ben, reason: "x")
      sign_in(pat)

      post workspace_moderation_removal_request_hide_path(community, request)
      expect(flash[:notice]).to eq(I18n.t("workspaces.moderation.hidden"))
      post workspace_moderation_removal_request_relay_path(community, request)
      expect(flash[:notice]).to eq(I18n.t("workspaces.moderation.relayed"))

      expect(request.reload).to have_attributes(hid_at: be_present, relayed_at: be_present)
      expect(anonymous.resources.first.reload.hidden_at).to be_present
    end

    it "offers no relay for a request about a named memory" do
      request = admin_request
      sign_in(pat)

      post workspace_moderation_removal_request_relay_path(community, request)

      expect_refused(community)
      expect(request.reload.relayed_at).to be_nil
    end
  end

  describe "a flag" do
    it "shows the flag and resolves it, bringing back what an urgent hide took" do
      flag = Flag.create!(flaggable: memory, flagger: ben, reason: "It mocks a teacher by name.")
      sign_in(pat)

      post workspace_moderation_flag_hide_path(community, flag)
      expect(words.reload.hidden_at).to be_present

      get workspace_moderation_flag_path(community, flag)
      expect(parsed_page.at_css("[data-subject-hidden]")).to be_present
      expect(parsed_page.at_css("[data-raised-by]").text).to include("Ben Okafor")

      post workspace_moderation_flag_resolution_path(community, flag), params: { outcome: "kept" }
      expect(flag.reload.outcome).to eq("kept")
      expect(words.reload.hidden_at).to be_nil
    end

    it "shows the admin it is about what it is, but not why, and nothing to answer" do
      flag = Flag.create!(flaggable: community_memory(community, pat, body: "My own year."), flagger: ben, reason: "It mocks a teacher by name.")
      sign_in(pat)

      get workspace_moderation_flag_path(community, flag)

      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("[data-not-yours]")).to be_present
      expect(response.body).not_to include("It mocks a teacher by name.")
      expect(parsed_page.at_css("[data-outcome-form]")).to be_nil
    end

    it "shows only the author's own parts of a flagged memory, not the reflections on it" do
      memory.add_reflection(by: person_in(community, "Cleo", "Marsh"), body: "I remember it differently.")
      flag = Flag.create!(flaggable: memory, flagger: ben, reason: "x")
      sign_in(pat)

      get workspace_moderation_flag_path(community, flag)

      expect(parsed_page.css("[data-subject-words]").map { |words| words.text.squish }).to eq([ "The regatta, the year it rained." ])
    end

    it "shows a flagged comment's words" do
      comment = Comment.create!(commentable: memory, author: ben, body: "Nobody liked that teacher.")
      flag = Flag.create!(flaggable: comment, flagger: person_in(community, "Cleo", "Marsh"), reason: "x")
      sign_in(pat)

      get workspace_moderation_flag_path(community, flag)

      expect(parsed_page.at_css("[data-subject-comment]").text).to include("Nobody liked that teacher.")
    end

    it "says when what it flagged is gone" do
      flag = Flag.create!(flaggable: memory, flagger: ben, reason: "x")
      flag.update_columns(flaggable_id: nil)
      sign_in(pat)

      get workspace_moderation_flag_path(community, flag)

      expect(parsed_page.at_css("[data-subject-gone]")).to be_present
    end
  end

  describe "a block report" do
    it "shows who reported whom and why, and closes" do
      report = Block.create!(workspace: community, blocker: ben, blocked: ana).report!(reason: "harassment", note: "Keeps writing to me.")
      sign_in(pat)

      get workspace_moderation_block_report_path(community, report)
      expect(parsed_page.at_css("h1").text.squish).to eq(I18n.t("workspaces.moderation.block_reports.show.heading", reporter: "Ben Okafor", reported: "Ana Ruiz"))
      expect(parsed_page.at_css("[data-note]").text.squish).to eq("Keeps writing to me.")

      post workspace_moderation_block_report_resolution_path(community, report)
      expect(flash[:notice]).to eq(I18n.t("workspaces.moderation.block_report_closed"))
      expect(report.reload).not_to be_open
    end

    it "is not found by the admin it is about" do
      report = Block.create!(workspace: community, blocker: ben, blocked: pat).report!(reason: "harassment")
      sign_in(pat)

      expect(answer_of(workspace_moderation_block_report_path(community, report))).to eq([ 302, root_url, I18n.t("errors.not_found") ])
    end
  end

  it "is closed to a member, the author it is about and a guest the same way as an item that never was" do
    request = admin_request
    guest = member_in(community, :viewer)
    answers = [ ben, ana, guest ].flat_map do |person|
      sign_in(person)
      [ answer_of(workspace_moderation_removal_request_path(community, request)),
        answer_of { post workspace_moderation_removal_request_decision_path(community, request), params: { outcome: "kept" } } ]
    end

    expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
    expect(request.reload).to be_open
  end

  it "keeps changes to a sensible number an hour, across items" do
    with_real_rate_limits
    flags = Array.new(ModerationItems::CHANGES_AN_HOUR + 1) do |n|
      Flag.create!(flaggable: community_memory(community, ana, body: "Year #{n}."), flagger: ben, reason: "x")
    end
    sign_in(pat)

    flags.first(ModerationItems::CHANGES_AN_HOUR).each { |flag| post workspace_moderation_flag_hide_path(community, flag) }
    expect(Flag.where.not(hid_at: nil).count).to eq(ModerationItems::CHANGES_AN_HOUR)

    post workspace_moderation_flag_hide_path(community, flags.last)
    expect(flash[:alert]).to eq(I18n.t("workspaces.moderation.rate_limited"))
    expect(flags.last.reload.hid_at).to be_nil
  end
end
