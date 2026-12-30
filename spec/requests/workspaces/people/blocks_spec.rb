require "rails_helper"

# Blocking someone from their page, and lifting it there. One step, no reason asked, and the person blocked is never
# told. /docs/developer/blocks
RSpec.describe "Blocking someone", type: :request, community_members: true, taking_part: true do
  describe "on their page and the list of people" do
    def actions = parsed_page.at_css("[data-person-blocking]")

    it "offers to block them, and nothing on the viewer's own page" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      sign_in(viewer)

      get workspace_person_path(community, ben_here)
      expect(actions.at_css("a[href='#{new_workspace_person_block_path(community, ben_here)}']").text.squish)
        .to eq(I18n.t("workspaces.people.show.block", name: "Ben Okafor"))
      expect(parsed_page.at_css("[data-person-memories] ~ [data-person-blocking]")).to be_present

      get workspace_person_path(community, membership_of(viewer, community))
      expect(actions).to be_nil
    end

    it "tells the blocker they blocked them, with unblock and tell-the-admins, and marks them on the list for the blocker only" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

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
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      block_in_every_community(viewer, ben)
      BlockReport.create!(workspace: community, reporter: viewer, reported: ben, reason: "other")
      sign_in(viewer)

      get workspace_person_path(community, ben_here)

      expect(actions.text.squish).to include(I18n.t("workspaces.people.show.blocked_everywhere", name: "Ben Okafor"))
      expect(actions.at_css("a[href='#{new_workspace_person_block_report_path(community, ben_here)}']")).to be_nil
    end

    it "asks the database the same number of questions for the People list with many blocked people as with one" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")

      Block.create!(workspace: community, blocker: viewer, blocked: ben)
      sign_in(viewer)
      one = selects_for(workspace_people_path(community))
      Block.create!(workspace: community, blocker: viewer, blocked: person_in(community, "Cleo", "Marsh", arrived_year: 1990))
      block_in_every_community(viewer, person_in(community, "Dev", "Patel", :viewer))
      Block.create!(workspace: community, blocker: person_in(community, "Sam", "Ito"), blocked: viewer)

      expect(selects_for(workspace_people_path(community))).to eq(one)
    end
  end

  describe "the block page" do
    it "says what a block does, that they aren't told, and offers every community they share, its hint described" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      sign_in(viewer)

      get new_workspace_person_block_path(community, ben_here)

      expect(response).to have_http_status(:ok)
      text = parsed_page.text.squish
      expect(text).to include(I18n.t("workspaces.people.blocks.new.heading", name: "Ben Okafor"))
      expect(text).to include(I18n.t("workspaces.people.blocks.new.not_told", name: "Ben Okafor"))
      box = parsed_page.at_css("input[type=checkbox][name='block[everywhere]']")
      expect(parsed_page.at_css("##{box['aria-describedby']}").text.squish).to eq(I18n.t("workspaces.people.blocks.new.everywhere_hint"))
      expect(parsed_page.css("form textarea, form select")).to be_empty
    end

    it "sends someone already blocked, here or for every community, back to the person's page" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      Block.create!(workspace: community, blocker: viewer, blocked: ben)
      sign_in(viewer)
      get new_workspace_person_block_path(community, ben_here)
      expect(response).to redirect_to(workspace_person_path(community, ben_here))

      Block.delete_all
      block_in_every_community(viewer, ben)
      get new_workspace_person_block_path(community, ben_here)
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
    end
  end

  describe "blocking" do
    it "blocks them here, asks no reason, tells nobody, and then asks whether the admins should know" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      ben_here
      sign_in(viewer)

      expect {
        post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "0" } }
      }.not_to change { [ Noticed::Notification.count, ActivityLog.count, ActionMailer::Base.deliveries.size ] }

      block = Block.find_by!(blocker: viewer, blocked: ben)
      expect([ block.workspace, block.everywhere ]).to eq([ community, false ])
      expect(response).to redirect_to(new_workspace_person_block_report_path(community, ben_here))
      follow_redirect!
      expect(parsed_page.at_css("[data-blocked-line]").text.squish)
        .to eq(I18n.t("workspaces.people.block_reports.new.blocked", name: "Ben Okafor"))
    end

    it "enqueues nothing: no mail, no notice, no job" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      ben_here
      sign_in(viewer)

      expect { post workspace_person_block_path(community, ben_here) }.not_to have_enqueued_job
      expect { delete workspace_person_block_path(community, ben_here) }.not_to have_enqueued_job
    end

    it "blocks them in every community they share when the box is ticked" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      sign_in(viewer)

      post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "1" } }

      expect(Block.find_by!(blocker: viewer, blocked: ben).everywhere).to be(true)
    end

    it "answers a second block the same as the first, keeping one" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      sign_in(viewer)
      post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "0" } }

      post workspace_person_block_path(community, ben_here), params: { block: { everywhere: "1" } }

      expect(Block.where(blocker: viewer, blocked: ben).pluck(:everywhere)).to eq([ false ])
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
    end

    it "adds nothing when a block made for every community already holds here" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      block_in_every_community(viewer, ben)
      sign_in(viewer)

      post workspace_person_block_path(community, ben_here)

      expect(Block.where(workspace: community)).to be_empty
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
    end

    it "lets a member block an admin, and an admin block a member" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")

      admin = person_in(community, "Pat", "Lind", :admin)
      sign_in(viewer)
      post workspace_person_block_path(community, membership_of(admin, community))
      sign_in(admin)
      post workspace_person_block_path(community, membership_of(viewer, community))

      expect(Block.where(workspace: community).pluck(:blocker_id, :blocked_id)).to contain_exactly([ viewer.id, admin.id ], [ admin.id, viewer.id ])
    end

    it "answers yourself, someone who left, another community's member and an unknown id alike: not found" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")

      sign_in(viewer)
      left_here = membership_of(person_in(community, "Cleo", "Marsh"), community)
      left_here.leave!
      elsewhere = create(:membership, workspace: create(:workspace))

      answers = [ membership_of(viewer, community).id, left_here.id, elsewhere.id, 999_999, "x" ].map do |id|
        answer_of { post workspace_person_block_path(community, id) }
      end

      expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
      expect(Block.count).to eq(0)
    end
  end

  describe "who may reach the blocking pages at all" do
    def requests(person, community:)
      [
        -> { get new_workspace_person_block_path(community, person) },
        -> { post workspace_person_block_path(community, person) },
        -> { delete workspace_person_block_path(community, person) },
        -> { get new_workspace_person_block_report_path(community, person) },
        -> { post workspace_person_block_report_path(community, person), params: { block_report: { reason: "other" } } },
        -> { post workspace_block_prompts_path(community), params: { person_id: person.id, answer: "block" } }
      ]
    end

    def answers(person, community:) = requests(person, community:).map { |request| answer_of { instance_exec(&request) } }

    it "turns a guest away with the community's refusal, as the people pages do" do
      community = lakeside
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      guest = person_in(community, "Dev", "Patel", :viewer)
      sign_in(guest)
      people_answer = answer_of(workspace_people_path(community))

      expect(answers(ben_here, community:).uniq).to eq([ people_answer ])
      expect(Block.count + BlockReport.count + BlockPrompt.count).to eq(0)
    end

    it "answers someone who isn't in the community as for a community that isn't there" do
      community = lakeside
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      ben_here
      sign_in(create(:membership, workspace: create(:workspace)).user)

      expect(answers(ben_here, community:).uniq).to eq([ [ 302, workspaces_url, I18n.t("workspaces.not_found") ] ])
    end

    it "asks someone signed out to sign in" do
      community = lakeside
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      ben_here

      expect(answers(ben_here, community:).map { |answer| answer.first(2) }.uniq).to eq([ [ 302, new_session_url ] ])
      expect(Block.count).to eq(0)
    end
  end

  describe "limits" do
    def block_and_unblock(times, ben_here:, community:)
      Array.new(times) do |i|
        i.even? ? post(workspace_person_block_path(community, ben_here)) : delete(workspace_person_block_path(community, ben_here))
        flash[:alert]
      end
    end

    it "keeps blocks and unblocks to a sensible number an hour for each person, Settings counting too, and lets them go on later" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)
      limit = Workspaces::People::BlocksController::CHANGES_AN_HOUR

      with_real_rate_limits
      cleo = person_in(community, "Cleo", "Marsh")
      sign_in(viewer)

      expect(block_and_unblock(limit - 1, ben_here:, community:).compact).to be_empty
      patch settings_block_path(Block.create!(workspace: community, blocker: viewer, blocked: cleo)), params: { block: { everywhere: "1" } }
      post workspace_person_block_path(community, ben_here)
      expect(flash[:alert]).to eq(I18n.t("workspaces.people.blocks.rate_limited"))
      delete settings_block_path(Block.find_by!(blocker: viewer, blocked: cleo))
      expect(flash[:alert]).to eq(I18n.t("settings.blocks.rate_limited"))

      sign_in(cleo)
      post workspace_person_block_path(community, ben_here)
      expect(flash[:alert]).to be_nil

      travel 61.minutes
      sign_in(viewer)
      post workspace_person_block_path(community, ben_here)
      expect(flash[:alert]).to be_nil
    end
  end

  describe "unblocking from their page" do
    it "lifts the block here, telling nobody" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      Block.create!(workspace: community, blocker: viewer, blocked: ben)
      sign_in(viewer)

      expect { delete workspace_person_block_path(community, ben_here) }.not_to change(Noticed::Notification, :count)

      expect(Block.count).to eq(0)
      expect(response).to redirect_to(workspace_person_path(community, ben_here))
      expect(flash[:notice]).to eq(I18n.t("workspaces.people.blocks.destroy.unblocked", name: "Ben Okafor"))
    end

    it "lifts a block made for every community from any of them, and never someone else's block" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)

      block_in_every_community(viewer, ben)
      theirs = Block.create!(workspace: community, blocker: ben, blocked: viewer)
      cleos = Block.create!(workspace: community, blocker: person_in(community, "Cleo", "Marsh"), blocked: ben)
      sign_in(viewer)

      delete workspace_person_block_path(community, ben_here)

      expect(Block.all).to contain_exactly(theirs, cleos)
      expect(flash[:notice]).to eq(I18n.t("workspaces.people.blocks.destroy.unblocked", name: "Ben Okafor"))
    end
  end

  describe "in an archived community" do
    it "still blocks: a block protects the blocker, it posts nothing" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)
      ben_here
      community.archive!
      sign_in(viewer)

      post workspace_person_block_path(community, ben_here)

      expect(Block.where(blocker: viewer, blocked: ben)).to exist
    end

    it "still offers Unblock on their page, and unblocks" do
      community = lakeside
      viewer = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      ben_here = membership_of(ben, community)
      ben_here
      community.archive!
      sign_in(viewer)

      Block.create!(workspace: community, blocker: viewer, blocked: ben)

      get workspace_person_path(community, ben_here)
      expect(parsed_page.at_css("form[action='#{workspace_person_block_path(community, ben_here)}'] button")).to be_present

      delete workspace_person_block_path(community, ben_here)
      expect(Block.count).to eq(0)
    end
  end
end
