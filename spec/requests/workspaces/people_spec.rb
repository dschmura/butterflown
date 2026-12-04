require "rails_helper"

# A community's people and each person's page: who is here, and their memories as the viewer can see them.
# /docs/developer/people
RSpec.describe "People in a community", type: :request, community_members: true, taking_part: true do
  def names_listed = parsed_page.css("[data-person] [data-person-name]").map { |name| name.text.squish }

  def mention_on(memory, by:, person:) = memory.resources.first.mention(by: by, person: person).tap(&:save!)

  def answer_of(path)
    get path
    [ response.status, response.location, flash[:alert] ]
  end

  describe "the directory" do
    it "lists the community's current members and guests by name, guests marked, with the years they were there" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      person_in(community, "Cleo", "Marsh", arrived_year: 1994, left_year: 1998, left_year_approximate: true)
      guest = person_in(community, "Dev", "Patel", :viewer)
      membership_of(person_in(community, "Rosa", "Lind"), community).leave!
      sign_in(viewer)

      get workspace_people_path(community)

      expect(response).to have_http_status(:ok)
      expect(names_listed).to eq([ "Ben Okafor", "Cleo Marsh", "Dev Patel" ])
      expect(parsed_page.at_css("[data-person='#{membership_of(guest, community).id}']").text)
        .to include(I18n.t("workspaces.people.person.guest"))
      expect(parsed_page.text.squish).to include(I18n.t("workspaces.people.years.both", arrived: "1994", left: "around 1998"))
    end

    it "lists people who blocked the viewer and people they blocked, like the member list" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      blocker = person_in(community, "Cleo", "Marsh")
      blocked = person_in(community, "Dev", "Patel")
      Block.create!(workspace: community, blocker: blocker, blocked: viewer)
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)
      sign_in(viewer)

      get workspace_people_path(community)

      expect(names_listed).to eq([ "Ben Okafor", "Cleo Marsh", "Dev Patel" ])
    end

    it "offers Find a person, however few people there are, matching only each name" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      sign_in(viewer)

      get workspace_people_path(community)

      expect(parsed_page.at_css("input[type=search]#find-a-person")).to be_present
      expect(parsed_page.css("[data-filter-row] [data-filter-text]").map(&:text)).to eq([ "Ben Okafor" ])
    end

    it "asks the database the same number of questions for many people as for a few, guests, years and blocks among them" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      person_in(community, "Cleo", "Marsh")
      sign_in(viewer)
      few = selects_for(workspace_people_path(community))
      person_in(community, "Dev", "Patel", :viewer)
      blocked = person_in(community, "Rosa", "Lind", arrived_year: 1990, arrived_year_approximate: true)
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)
      Block.create!(workspace: community, blocker: person_in(community, "Sam", "Ito", left_year: 1999), blocked: viewer)
      person_in(community, "Pat", "Ruiz", :admin, arrived_year: 1985, left_year: 1989)

      expect(selects_for(workspace_people_path(community))).to eq(few)
    end
  end

  describe "a person's page" do
    it "shows the memories they shared and the ones that name them, as the viewer can see them, newest first" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      cleo = person_in(community, "Cleo", "Marsh", mention_setting: "okay")
      author = person_in(community, "Ana", "Ruiz")
      shared = travel_to(2.days.ago) { community_memory(community, cleo, body: "The boathouse.") }
      named = travel_to(1.day.ago) { community_memory(community, author, body: "Cleo at the regatta.") }
      mention_on(named, by: author, person: cleo)
      community_memory(community, cleo, body: "Just for me.", visibility: "only_me")
      community_memory(community, cleo, body: "Unsigned.", anonymous: true)
      sign_in(viewer)

      get workspace_person_path(community, membership_of(cleo, community))

      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("h1").text.squish).to eq("Cleo Marsh")
      expect(memories_listed).to eq([ named.id, shared.id ])
    end

    it "leaves off a memory whose mention of them they haven't approved, or took their name off" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      cleo = person_in(community, "Cleo", "Marsh", mention_setting: "approve")
      author = person_in(community, "Ana", "Ruiz")
      waiting = community_memory(community, author, body: "Cleo at the regatta.")
      mention_on(waiting, by: author, person: cleo)
      unnamed = community_memory(community, author, body: "Cleo at the fair.")
      mention_on(unnamed, by: author, person: cleo).tap(&:approve!).unname!
      approved = community_memory(community, author, body: "Cleo at the dock.")
      mention_on(approved, by: author, person: cleo).approve!
      sign_in(viewer)

      get workspace_person_path(community, membership_of(cleo, community))

      expect(memories_listed).to eq([ approved.id ])
    end

    it "never shows an anonymous memory, which can't name anyone and isn't shown as anyone's" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      ana = person_in(community, "Ana", "Ruiz")
      cleo = person_in(community, "Cleo", "Marsh", mention_setting: "okay")
      anonymous = community_memory(community, ana, body: "Cleo at the regatta.", anonymous: true)
      refused = anonymous.resources.first.mention(by: ana, person: cleo)
      sign_in(viewer)

      pages = [ ana, cleo ].map do |person|
        get workspace_person_path(community, membership_of(person, community))
        [ memories_listed, response.body.include?("Cleo at the regatta.") ]
      end

      expect(refused).not_to be_persisted
      expect(pages).to eq([ [ [], false ], [ [], false ] ])
    end

    it "shows nothing of theirs across a block, either way, and reads like a page with nothing to show" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      blocker = person_in(community, "Cleo", "Marsh")
      community_memory(community, blocker, body: "The boathouse.")
      Block.create!(workspace: community, blocker: blocker, blocked: viewer)
      quiet = person_in(community, "Dev", "Patel")
      sign_in(viewer)

      get workspace_person_path(community, membership_of(blocker, community))
      blocked_page = parsed_page.at_css("[data-person-memories]").text.squish
      get workspace_person_path(community, membership_of(quiet, community))

      expect(memories_listed).to be_empty
      expect(blocked_page).to eq(parsed_page.at_css("[data-person-memories]").text.squish.gsub("Dev Patel", "Cleo Marsh"))
    end

    it "opens a guest's page, with the memories that name them" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      guest = person_in(community, "Dev", "Patel", :viewer, mention_setting: "okay")
      named = community_memory(community, viewer, body: "Dev came to the regatta.", visible_to_guests: true)
      mention_on(named, by: viewer, person: guest)
      sign_in(viewer)

      get workspace_person_path(community, membership_of(guest, community))

      expect(memories_listed).to eq([ named.id ])
    end

    it "asks the database the same number of questions for many memories as for one" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      cleo = person_in(community, "Cleo", "Marsh", mention_setting: "okay")
      community_memory(community, cleo)
      sign_in(viewer)
      page = workspace_person_path(community, membership_of(cleo, community))
      one = selects_for(page)
      4.times { community_memory(community, cleo).resources.first.tag_with("Boathouse", by: cleo) }

      expect(selects_for(page)).to eq(one)
    end
  end

  describe "who is answered how" do
    it "answers someone who has left, another community's member and a malformed id as not found, alike" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      gone = person_in(community, "Rosa", "Lind")
      membership_of(gone, community).leave!
      elsewhere = lakeside(name: "Harbor Camp")
      outsider = person_in(elsewhere, "Sam", "Ito")
      sign_in(viewer)

      answers = [ membership_of(gone, community).id, membership_of(outsider, elsewhere).id, "not-a-number" ]
        .map { |id| answer_of(workspace_person_path(community, id)) }

      expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
    end

    it "turns a guest away from both pages with the community's refusal, as the person pages are for members (Q154)" do
      community = lakeside
      cleo = person_in(community, "Cleo", "Marsh")
      guest = person_in(community, "Dev", "Patel", :viewer)
      sign_in(guest)

      answers = [ workspace_people_path(community), workspace_person_path(community, membership_of(cleo, community)) ]
        .map { |path| answer_of(path) }

      expect(answers.uniq).to eq([ [ 302, workspace_url(community), I18n.t("errors.not_authorized") ] ])
    end

    it "answers someone not in the community as for a community that isn't there, and asks someone signed out to sign in" do
      community = lakeside
      cleo = person_in(community, "Cleo", "Marsh")
      outsider = person_in(lakeside(name: "Harbor Camp"), "Sam", "Ito")
      paths = [ workspace_people_path(community), workspace_person_path(community, membership_of(cleo, community)) ]
      signed_out = paths.map { |path| answer_of(path).first(2) }
      sign_in(outsider)

      expect(paths.map { |path| answer_of(path) }.uniq).to eq([ [ 302, workspaces_url, I18n.t("workspaces.not_found") ] ])
      expect(signed_out.uniq).to eq([ [ 302, new_session_url ] ])
    end

    it "opens both pages in an archived community, which is read-only, not closed" do
      community = lakeside
      viewer = person_in(community, "Ben", "Okafor")
      cleo = person_in(community, "Cleo", "Marsh")
      community.archive!
      sign_in(viewer)

      statuses = [ workspace_people_path(community), workspace_person_path(community, membership_of(cleo, community)) ]
        .map { |path| answer_of(path).first }

      expect(statuses).to eq([ 200, 200 ])
    end
  end
end
