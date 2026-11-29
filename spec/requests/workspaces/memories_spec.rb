require "rails_helper"

RSpec.describe "Community memories", :photos, type: :request, community_members: true do
  def lakeside = create(:workspace, name: "Lakeside School", max_members: 20, anonymous_posting: true)


  def memory_by(author, community:, body:, visibility: "community", **attrs)
    create(:memory, workspace: community, author: author, visibility: visibility,
      resources: [ MemoryResource.new(kind: "written_reflection", body: body, contributor: author) ], **attrs)
  end

  describe "the feed" do
    it "shows what the viewer can see, newest first, and nothing else" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      older = memory_by(author, community: community, body: "The lake froze over that winter.")
      newer = memory_by(author, community: community, body: "Ms. Okafor read to us on the dock.")
      memory_by(author, community: community, body: "A draft nobody else sees.", visibility: "only_me")
      elsewhere = lakeside
      memory_by(member_in(elsewhere), community: elsewhere, body: "Somewhere else entirely.")
      older.update_columns(created_at: 2.days.ago)
      sign_in(viewer)

      get workspace_memories_path(community)

      expect(response).to have_http_status(:ok)
      shown = Nokogiri::HTML(response.body).css("[data-memory-card]").map { |card| card["data-memory-card"].to_i }
      expect(shown).to eq([ newer.id, older.id ])
      expect(response.body).not_to include("A draft nobody else sees.")
      expect(response.body).not_to include("Somewhere else entirely.")
    end

    it "shows the author their own drafts" do
      community = lakeside
      author = member_in(community)
      memory_by(author, community: community, body: "Only I can read this yet.", visibility: "only_me")
      sign_in(author)

      get workspace_memories_path(community)

      expect(response.body).to include("Only I can read this yet.")
    end

    it "leaves out what the viewer hid for themselves, and whoever they blocked" do
      community = lakeside
      viewer = member_in(community)
      blocked = member_in(community)
      memory_by(blocked, community: community, body: "Written by someone they blocked.")
      memory_by(member_in(community), community: community, body: "Hidden for the viewer.").hide_for!(viewer)
      memory_by(member_in(community), community: community, body: "Still in the feed.")
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)
      sign_in(viewer)

      get workspace_memories_path(community)

      expect(response.body).to include("Still in the feed.")
      expect(response.body).not_to include("Written by someone they blocked.")
      expect(response.body).not_to include("Hidden for the viewer.")
    end

    it "keeps an anonymous memory in the blocker's feed, so the block can't point at its author" do
      community = lakeside
      viewer = member_in(community)
      author = member_in(community)
      memory_by(author, community: community, body: "Posted without a name.", anonymous: true)
      Block.create!(workspace: community, blocker: viewer, blocked: author)
      sign_in(viewer)

      get workspace_memories_path(community)

      expect(response.body).to include("Posted without a name.")
      expect(response.body).not_to include(author.full_name)
    end

    it "says so when there is nothing to see yet" do
      community = lakeside
      sign_in(member_in(community))

      get workspace_memories_path(community)

      expect(response.body).to include(I18n.t("workspaces.memories.index.empty"))
    end

    it "keeps out someone who isn't a member" do
      community = lakeside
      memory_by(member_in(community), community: community, body: "For members only.")
      sign_in(create(:user))

      get workspace_memories_path(community)

      expect(response).to redirect_to(workspaces_path)
    end
  end

  describe "a memory" do
    it "shows its words, its reflections with their comments, and the comments under it" do
      community = lakeside
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = memory_by(author, community: community, body: "We rowed across at dawn.")
      reflection = memory.add_reflection(by: writer, body: "I remember the fog that morning.")
      Comment.create!(commentable: reflection, author: viewer, body: "The fog was the best part.")
      Comment.create!(commentable: memory, author: writer, body: "Thank you for writing this.")
      sign_in(viewer)

      get workspace_memory_path(community, memory)

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("[data-memory-body]").text).to include("We rowed across at dawn.")
      reflection_node = page.at_css("[data-reflection='#{reflection.id}']")
      expect(reflection_node.text).to include("I remember the fog that morning.", writer.full_name, "The fog was the best part.")
      expect(page.at_css("[data-memory-comments]").text).to include("Thank you for writing this.")
      expect(page.at_css("[data-memory-comments]").text).not_to include("The fog was the best part.")
    end

    it "credits an anonymous memory to a community member, never by name" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "I never told anyone.", anonymous: true)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(response.body).to include(I18n.t("memories.credit.anonymous"))
      expect(response.body).not_to include(author.full_name)
    end

    it "credits someone who left as a former member, and by no name once they removed it" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "My last spring there.")
      community.memberships.find_by!(user: author).leave!(remove_name: true)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(response.body).to include(I18n.t("memories.credit.former_member"))
      expect(response.body).not_to include(author.full_name)
    end

    it "serves its photos only through the photo controller, with their alt text and caption" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "The boathouse.")
      photo = photo_on(memory, by: author, alt_text: "Six canoes stacked by the boathouse door", body: "Before the regatta")
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      image = Nokogiri::HTML(response.body).at_css("img[alt='Six canoes stacked by the boathouse door']")
      expect(image["src"]).to eq(memory_photo_path(photo))
      expect(response.body).to include("Before the regatta")
      expect(response.body).not_to include("/rails/active_storage/")
    end

    it "shows a photo's date and place only when its contributor shared them" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "Graduation.")
      photo_on(memory, by: author, taken_on: "June 1998", place: "The north field")
      photo_on(memory, by: author, alt_text: "The stage, empty", taken_on: "May 1999", place: "The chapel", share_details: true)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(response.body).to include("May 1999", "The chapel")
      expect(response.body).not_to include("June 1998")
      expect(response.body).not_to include("The north field")
    end

    it "names a person mentioned on it once they approved" do
      community = lakeside
      author = member_in(community)
      named = member_in(community)
      waiting = member_in(community)
      memory = memory_by(author, community: community, body: "The three of us on the porch.")
      memory.resources.first.mention(by: author, person: named).approve!
      memory.resources.first.mention(by: author, person: waiting)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(response.body).to include(named.full_name)
      expect(response.body).not_to include(waiting.full_name)
    end

    it "keeps a content warning's resource folded until the reader opens it" do
      community = lakeside
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community",
        resources: [ MemoryResource.new(kind: "written_reflection", body: "What happened in the dorm.", content_warning: "Abuse", contributor: author) ])
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      warning = Nokogiri::HTML(response.body).at_css("details[data-content-warning]")
      expect(warning).to be_present
      expect(warning["open"]).to be_nil
      expect(warning.at_css("summary").text).to include("Abuse")
    end

    # The answer for a memory that doesn't exist, so a refusal can't say one is there.
    def expect_not_found
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(response.body).not_to include("Private.", "Over there.")
    end

    it "answers as if it didn't exist, for someone it isn't shared with" do
      community = lakeside
      memory = memory_by(member_in(community), community: community, body: "Private.", visibility: "only_me")
      viewer = member_in(community)
      sign_in(viewer)

      get workspace_memory_path(community, memory.id + 1000)
      expect_not_found
      get workspace_memory_path(community, memory)
      expect_not_found
    end

    it "answers as if it didn't exist, through another community's address" do
      community = lakeside
      elsewhere = lakeside
      viewer = member_in(community)
      create(:membership, workspace: elsewhere, user: viewer)
      memory = memory_by(member_in(elsewhere), community: elsewhere, body: "Over there.")
      sign_in(viewer)

      get workspace_memory_path(community, memory)

      expect_not_found
    end
  end
end
