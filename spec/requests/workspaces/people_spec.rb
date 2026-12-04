require "rails_helper"

# A community's people and each person's page: who is here, and their memories as the viewer can see them.
# /docs/developer/people
RSpec.describe "People in a community", type: :request, community_members: true, taking_part: true do
  def person(community, first, last = "Marsh", *traits, **attrs)
    member_in(community, *traits, user: create(:user, first_name: first, last_name: last), **attrs)
  end

  def membership_of(user, community) = community.memberships.find_by!(user: user)

  def names_listed = parsed_page.css("[data-person] [data-person-name]").map { |name| name.text.squish }

  describe "the directory" do
    it "lists the community's current members and guests by name, guests marked, with the years they were there" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      person(community, "Cleo", arrived_year: 1994, left_year: 1998, left_year_approximate: true)
      guest = person(community, "Dev", "Patel", :viewer)
      membership_of(person(community, "Rosa", "Lind"), community).leave!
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
      viewer = person(community, "Ben", "Okafor")
      blocker = person(community, "Cleo")
      blocked = person(community, "Dev", "Patel")
      Block.create!(workspace: community, blocker: blocker, blocked: viewer)
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)
      sign_in(viewer)

      get workspace_people_path(community)

      expect(names_listed).to eq([ "Ben Okafor", "Cleo Marsh", "Dev Patel" ])
    end

    it "offers Find a person, however few people there are" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      sign_in(viewer)

      get workspace_people_path(community)

      expect(parsed_page.at_css("input[type=search]#find-a-person")).to be_present
    end

    it "turns a guest away, as the person pages are for members" do
      community = lakeside
      guest = person(community, "Dev", "Patel", :viewer)
      sign_in(guest)

      get workspace_people_path(community)

      expect_refused(community)
    end

    it "asks the database the same number of questions for many people as for a few" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      person(community, "Cleo")
      sign_in(viewer)
      few = selects_for(workspace_people_path(community))
      4.times { |n| person(community, "Sam#{n}", arrived_year: 1990 + n) }

      expect(selects_for(workspace_people_path(community))).to eq(few)
    end
  end

  describe "a person's page" do
    it "shows the memories they shared and the ones that name them, as the viewer can see them, newest first" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      cleo = person(community, "Cleo", mention_setting: "okay")
      author = person(community, "Ana", "Ruiz")
      shared = community_memory(community, cleo, body: "The boathouse.")
      named = community_memory(community, author, body: "Cleo at the regatta.")
      named.resources.first.mention(by: author, person: cleo)
      community_memory(community, cleo, body: "Just for me.", visibility: "only_me")
      community_memory(community, cleo, body: "Unsigned.", anonymous: true)
      sign_in(viewer)

      get workspace_person_path(community, membership_of(cleo, community))

      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("h1").text.squish).to eq("Cleo Marsh")
      expect(memories_listed).to eq([ named.id, shared.id ])
    end

    it "shows nothing of theirs across a block, either way, and reads like a page with nothing to show" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      blocker = person(community, "Cleo")
      community_memory(community, blocker, body: "The boathouse.")
      Block.create!(workspace: community, blocker: blocker, blocked: viewer)
      quiet = person(community, "Dev", "Patel")
      sign_in(viewer)

      get workspace_person_path(community, membership_of(blocker, community))
      blocked_page = parsed_page.at_css("[data-person-memories]").text.squish
      get workspace_person_path(community, membership_of(quiet, community))

      expect(memories_listed).to be_empty
      expect(blocked_page).to eq(parsed_page.at_css("[data-person-memories]").text.squish.gsub("Dev Patel", "Cleo Marsh"))
    end

    it "answers someone who has left and another community's member as not found, alike" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      gone = person(community, "Rosa", "Lind")
      membership_of(gone, community).leave!
      elsewhere = lakeside(name: "Harbor Camp")
      outsider = person(elsewhere, "Sam", "Ito")
      sign_in(viewer)

      answers = [ membership_of(gone, community), membership_of(outsider, elsewhere) ].map do |membership|
        get workspace_person_path(community, membership)
        [ response.status, flash[:alert] ]
      end

      expect(answers.uniq).to eq([ [ 302, I18n.t("errors.not_found") ] ])
    end

    it "opens a guest's page, with the memories that name them" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      guest = person(community, "Dev", "Patel", :viewer, mention_setting: "okay")
      named = community_memory(community, viewer, body: "Dev came to the regatta.", visible_to_guests: true)
      named.resources.first.mention(by: viewer, person: guest)
      sign_in(viewer)

      get workspace_person_path(community, membership_of(guest, community))

      expect(memories_listed).to eq([ named.id ])
    end

    it "asks the database the same number of questions for many memories as for one" do
      community = lakeside
      viewer = person(community, "Ben", "Okafor")
      cleo = person(community, "Cleo", mention_setting: "okay")
      community_memory(community, cleo)
      sign_in(viewer)
      page = workspace_person_path(community, membership_of(cleo, community))
      one = selects_for(page)
      4.times { community_memory(community, cleo).resources.first.tag_with("Boathouse", by: cleo) }

      expect(selects_for(page)).to eq(one)
    end
  end
end
