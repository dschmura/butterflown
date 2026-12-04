require "rails_helper"

# Browsing a community by its tags, a memory's tags as links into the feed, and searching memories' words, always
# inside what the viewer can see. /docs/developer/browsing
RSpec.describe "Browsing and searching a community", type: :request, community_members: true, taking_part: true do
  def tag_named(community, name) = Tag.find_by!(workspace: community, normalized_name: Tag.normalized(name))

  describe "the feed, filtered by a tag" do
    it "shows only the memories carrying it, says so, and links back to every memory" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      musical = tagged_memory(community, author, "Spring Musical")
      community_memory(community, author)
      sign_in(viewer)

      get workspace_path(community, tag: tag_named(community, "Spring Musical").id)

      expect(memories_listed).to eq([ musical.id ])
      expect(parsed_page.at_css("[data-feed-filter]").text.squish).to include(I18n.t("workspaces.memories.index.filtered.heading", tags: "Spring Musical"))
      expect(parsed_page.at_css("[data-feed-filter] a[href='#{workspace_path(community)}']")).to be_present
    end

    it "needs every tag asked for" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      both = tagged_memory(community, author, "Spring Musical").tap { |memory| memory.tag_with("1998", by: author) }
      tagged_memory(community, author, "1998")
      sign_in(viewer)

      get workspace_path(community, tag: [ tag_named(community, "Spring Musical").id, tag_named(community, "1998").id ])

      expect(memories_listed).to eq([ both.id ])
    end

    it "answers a tag only on what the viewer can't see, another community's, and one that never was, alike, naming none" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, author, "Ana's move", visibility: "only_me")
      elsewhere = lakeside(name: "Harbor Camp")
      tagged_memory(elsewhere, member_in(elsewhere), "Harbor Day")
      sign_in(viewer)

      answers = [ tag_named(community, "Ana's move").id, tag_named(elsewhere, "Harbor Day").id, Tag.maximum(:id) + 1 ].map do |id|
        get workspace_path(community, tag: id)
        [ response.status, flash[:alert], response.body.include?("move") || response.body.include?("Harbor Day") ]
      end

      expect(answers.uniq).to eq([ [ 302, I18n.t("errors.not_found"), false ] ])
    end
  end

  describe "a memory's tags" do
    it "link to the feed filtered by each one, named for where they lead" do
      community = lakeside
      author = member_in(community)
      memory = tagged_memory(community, author, "Spring Musical")
      sign_in(author)

      get workspace_memory_path(community, memory)

      link = parsed_page.at_css("[data-memory-tags] a")
      expect(link["href"]).to eq(workspace_path(community, tag: tag_named(community, "Spring Musical").id))
      expect(link.text.squish).to eq("Spring Musical #{I18n.t('workspaces.memories.tag_list.leads_to')}")
    end
  end

  describe "the Browse page" do
    it "lists the community's tags the viewer knows, by name, each leading to its memories, and none they don't" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, author, "Winter Fair")
      tagged_memory(community, author, "Boathouse")
      tagged_memory(community, author, "Ana's move", visibility: "only_me")
      sign_in(viewer)

      get workspace_browse_path(community)

      expect(response).to have_http_status(:ok)
      expect(parsed_page.css("[data-browse-tag] [data-tag-name]").map(&:text)).to eq([ "Boathouse", "Winter Fair" ])
      expect(parsed_page.text).not_to include("Ana's move")
    end

    it "offers a guest the tags on what was opened to them, and no people" do
      community = lakeside
      author = member_in(community)
      guest = member_in(community, :viewer)
      tagged_memory(community, author, "Harbor Day", visible_to_guests: true)
      tagged_memory(community, author, "Boathouse")
      sign_in(guest)

      get workspace_browse_path(community)

      expect(parsed_page.css("[data-browse-tag] [data-tag-name]").map(&:text)).to eq([ "Harbor Day" ])
      expect(parsed_page.at_css("a[href='#{workspace_people_path(community)}']")).to be_nil
    end

    it "asks the database the same number of questions for many tags as for one" do
      community = lakeside
      author = member_in(community)
      tagged_memory(community, author, "Boathouse")
      sign_in(author)
      one = selects_for(workspace_browse_path(community))
      %w[Prom 1998 Harbor\ Day].each { |name| tagged_memory(community, author, name) }

      expect(selects_for(workspace_browse_path(community))).to eq(one)
    end
  end

  describe "searching" do
    it "finds memories by their words among those the viewer can see" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      found = community_memory(community, author, body: "The spring regatta, in the rain.")
      community_memory(community, author, body: "The regatta, just for me.", visibility: "only_me")
      community_memory(community, author, body: "The winter fair.")
      sign_in(viewer)

      get workspace_search_path(community, q: "regatta")

      expect(response).to have_http_status(:ok)
      expect(memories_listed).to eq([ found.id ])
      expect(parsed_page.at_css("#search-results-heading").text.squish).to eq(I18n.t("workspaces.searches.show.found", count: 1, query: "regatta"))
    end

    it "asks for a longer search than one letter, and says when nothing matched" do
      community = lakeside
      viewer = member_in(community)
      sign_in(viewer)

      get workspace_search_path(community, q: "a")
      too_short = parsed_page.at_css("[data-search-note]").text.squish
      get workspace_search_path(community, q: "regatta")

      expect(too_short).to eq(I18n.t("workspaces.searches.show.too_short", count: Memory::Search::SHORTEST))
      expect(parsed_page.text.squish).to include(I18n.t("workspaces.searches.show.none", query: "regatta"))
    end

    it "keeps searches to a sensible number a minute" do
      community = lakeside
      viewer = member_in(community)
      sign_in(viewer)
      allow(Rails.cache).to receive(:increment).and_call_original
      allow(Rails.cache).to receive(:increment).with(a_string_including("searches"), any_args)
        .and_return(Workspaces::SearchesController::SEARCHES_A_MINUTE + 1)

      get workspace_search_path(community, q: "regatta")

      expect(response).to redirect_to(workspace_browse_path(community))
      expect(flash[:alert]).to eq(I18n.t("workspaces.searches.show.rate_limited"))
    end

    it "asks the database the same number of questions for many matches as for one" do
      community = lakeside
      author = member_in(community)
      community_memory(community, author, body: "The regatta.").tag_with("Boathouse", by: author)
      sign_in(author)
      one = selects_for(workspace_search_path(community, q: "regatta"))
      4.times { community_memory(community, author, body: "Another regatta.").tag_with("Boathouse", by: author) }

      expect(selects_for(workspace_search_path(community, q: "regatta"))).to eq(one)
    end
  end
end
