require "rails_helper"

# Blocking someone from their page, and lifting it there. One step, no reason asked, and the person blocked is never
# told. /docs/developer/blocks
RSpec.describe "Blocking someone", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:viewer) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }
  let(:ben_here) { membership_of(ben, community) }

  def answer_of
    yield
    [ response.status, response.location, flash[:alert] ]
  end

  # A block made in another community both belong to, ticked for every community they share.
  def block_everywhere_from_elsewhere(blocker, blocked)
    elsewhere = create(:workspace, name: "Northside Choir")
    [ blocker, blocked ].each { |person| create(:membership, workspace: elsewhere, user: person) }
    Block.create!(workspace: elsewhere, blocker: blocker, blocked: blocked, everywhere: true)
  end

  describe "on their page and the list of people" do
    def actions = parsed_page.at_css("[data-person-blocking]")

    it "offers to block them, and nothing on the viewer's own page" do
      sign_in(viewer)

      get workspace_person_path(community, ben_here)
      expect(actions.at_css("a[href='#{new_workspace_person_block_path(community, ben_here)}']").text.squish)
        .to eq(I18n.t("workspaces.people.show.block", name: "Ben Okafor"))

      get workspace_person_path(community, membership_of(viewer, community))
      expect(actions).to be_nil
    end

    it "tells the blocker they blocked them, with unblock and tell-the-admins, and marks them on the list for the blocker only" do
      Block.create!(workspace: community, blocker: viewer, blocked: ben)
      sign_in(viewer)

      get workspace_person_path(community, ben_here)
      expect(actions.text.squish).to include(I18n.t("workspaces.people.show.blocked", name: "Ben Okafor"))
      expect(actions.at_css("form[action='#{workspace_person_block_path(community, ben_here)}'] button").text.squish)
        .to eq(I18n.t("workspaces.people.show.unblock", name: "Ben Okafor"))
      expect(actions.at_css("a[href='#{new_workspace_person_block_report_path(community, ben_here)}']")).to be_present

      get workspace_people_path(community)
      expect(parsed_page.at_css("[data-person='#{ben_here.id}'] [data-person-blocked]").text.squish)
        .to eq(I18n.t("workspaces.people.person.blocked"))

      sign_in(ben)
      get workspace_people_path(community)
      expect(parsed_page.css("[data-person-blocked]")).to be_empty
      get workspace_person_path(community, membership_of(viewer, community))
      expect(actions.text.squish).to eq(I18n.t("workspaces.people.show.block", name: "Ana Ruiz"))
    end

    it "says when the block holds in every community, and drops tell-the-admins once they have the report" do
      block_everywhere_from_elsewhere(viewer, ben)
      BlockReport.create!(workspace: community, reporter: viewer, reported: ben, reason: "other")
      sign_in(viewer)

      get workspace_person_path(community, ben_here)

      expect(actions.text.squish).to include(I18n.t("workspaces.people.show.blocked_everywhere", name: "Ben Okafor"))
      expect(actions.at_css("a[href='#{new_workspace_person_block_report_path(community, ben_here)}']")).to be_nil
    end
  end

  describe "the block page" do
    it "says what a block does, that they aren't told, and offers every community they share" do
      sign_in(viewer)

      get new_workspace_person_block_path(community, ben_here)

      expect(response).to have_http_status(:ok)
      text = parsed_page.text.squish
      expect(text).to include(I18n.t("workspaces.people.blocks.new.heading", name: "Ben Okafor"))
      expect(text).to include(I18n.t("workspaces.people.blocks.new.not_told", name: "Ben Okafor"))
      expect(parsed_page.at_css("input[type=checkbox][name='block[everywhere]']")).to be_present
      expect(parsed_page.css("form textarea, form select")).to be_empty
    end

    it "sends someone already blocked, here or for every community, back to the person's page" do
      Block.create!(workspace: community, blocker: viewer, blocked: ben)
      sign_in(viewer)
      get new_workspace_person_block_path(community, ben_here)
      expect(response).to redirect_to(workspace_person_path(community, ben_here))

      Block.delete_all
      block_everywhere_from_elsewhere(viewer, ben)
      get new_workspace_person_block_path(community, ben_here)
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
    end
  end

  describe "blocking" do
    it "blocks them here, asks no reason, tells nobody, and then asks whether the admins should know" do
      ben_here
      sign_in(viewer)

      expect {
        post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "0" } }
      }.not_to change { [ Noticed::Notification.count, ActivityLog.count ] }

      block = Block.find_by!(blocker: viewer, blocked: ben)
      expect([ block.workspace, block.everywhere ]).to eq([ community, false ])
      expect(response).to redirect_to(new_workspace_person_block_report_path(community, ben_here))
      expect(flash[:notice]).to eq(I18n.t("workspaces.people.blocks.create.blocked", name: "Ben Okafor"))
    end

    it "blocks them in every community they share when the box is ticked" do
      sign_in(viewer)

      post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "1" } }

      expect(Block.find_by!(blocker: viewer, blocked: ben).everywhere).to be(true)
    end

    it "answers a second block the same as the first, keeping one" do
      sign_in(viewer)
      post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "0" } }

      post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "1" } }

      expect(Block.where(blocker: viewer, blocked: ben).pluck(:everywhere)).to eq([ false ])
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
    end

    it "adds nothing when a block made for every community already holds here" do
      block_everywhere_from_elsewhere(viewer, ben)
      sign_in(viewer)

      post workspace_person_block_path(community, ben_here)

      expect(Block.where(workspace: community)).to be_empty
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
    end

    it "lets a member block an admin, and an admin block a member" do
      admin = person_in(community, "Pat", "Lind", :admin)
      sign_in(viewer)
      post workspace_person_block_path(community, membership_of(admin, community))
      sign_in(admin)
      post workspace_person_block_path(community, membership_of(viewer, community))

      expect(Block.where(workspace: community).pluck(:blocker_id, :blocked_id)).to contain_exactly([ viewer.id, admin.id ], [ admin.id, viewer.id ])
    end

    it "still blocks in an archived community: a block protects the blocker, it posts nothing" do
      viewer && ben_here
      community.archive!
      sign_in(viewer)

      post workspace_person_block_path(community, ben_here)

      expect(Block.where(blocker: viewer, blocked: ben)).to exist
    end

    it "answers yourself, someone who left, another community's member and an unknown id alike: not found" do
      sign_in(viewer)
      left = person_in(community, "Cleo", "Marsh")
      left_here = membership_of(left, community)
      left_here.leave!
      elsewhere = create(:membership, workspace: create(:workspace))

      answers = [ membership_of(viewer, community).id, left_here.id, elsewhere.id, 999_999, "x" ].map do |id|
        answer_of { post workspace_person_block_path(community, id) }
      end

      expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
      expect(Block.count).to eq(0)
    end

    it "turns a guest away the way the community's people pages do" do
      guest = person_in(community, "Dev", "Patel", :viewer)
      sign_in(guest)
      people_answer = answer_of { get workspace_people_path(community) }

      expect(answer_of { post workspace_person_block_path(community, ben_here) }).to eq(people_answer)
      expect(Block.count).to eq(0)
    end

    it "keeps blocks and unblocks to a sensible number an hour" do
      sign_in(viewer)
      counts = ActiveSupport::Cache::MemoryStore.new
      allow(Rails.cache).to receive(:increment).and_wrap_original { |_original, *args, **options| counts.increment(*args, **options) }
      limit = Workspaces::People::BlocksController::CHANGES_AN_HOUR

      answered = Array.new(limit) do |i|
        i.even? ? post(workspace_person_block_path(community, ben_here)) : delete(workspace_person_block_path(community, ben_here))
        response.status
      end
      post workspace_person_block_path(community, ben_here)

      expect(answered.uniq).to eq([ 302 ])
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
      expect(flash[:alert]).to eq(I18n.t("workspaces.people.blocks.rate_limited"))
    end
  end

  describe "unblocking from their page" do
    it "lifts the block here, telling nobody" do
      Block.create!(workspace: community, blocker: viewer, blocked: ben)
      sign_in(viewer)

      expect { delete workspace_person_block_path(community, ben_here) }.not_to change(Noticed::Notification, :count)

      expect(Block.count).to eq(0)
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
      expect(flash[:notice]).to eq(I18n.t("workspaces.people.blocks.destroy.unblocked", name: "Ben Okafor"))
    end

    it "lifts a block made for every community from any of them, and never someone else's block" do
      block_everywhere_from_elsewhere(viewer, ben)
      theirs = Block.create!(workspace: community, blocker: ben, blocked: viewer)
      cleos = Block.create!(workspace: community, blocker: person_in(community, "Cleo", "Marsh"), blocked: ben)
      sign_in(viewer)

      delete workspace_person_block_path(community, ben_here)

      expect(Block.all).to contain_exactly(theirs, cleos)
      expect(flash[:notice]).to eq(I18n.t("workspaces.people.blocks.destroy.unblocked", name: "Ben Okafor"))
    end
  end
end
