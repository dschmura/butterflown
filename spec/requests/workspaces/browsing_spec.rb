require "rails_helper"

# Browsing a community by its tags, a memory's tags as links into the feed, and searching memories' words, always
# inside what the viewer can see. /docs/developer/browsing
RSpec.describe "Browsing and searching a community", type: :request, community_members: true, taking_part: true do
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
      expect(parsed_page.at_css("title").text).to start_with(I18n.t("workspaces.memories.index.filtered.title", tags: "Spring Musical", community: "Lakeside School"))
      headings = parsed_page.css("h2").map { |heading| heading.text.squish }
      expect(headings).to include(I18n.t("workspaces.memories.index.filtered.heading", tags: "Spring Musical"))
      expect(headings).not_to include(I18n.t("workspaces.memories.index.heading"))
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

    it "keeps the tags on every page of the filtered feed" do
      community = lakeside
      author = member_in(community)
      21.times { tagged_memory(community, author, "Spring Musical") }
      sign_in(author)

      get workspace_path(community, tag: tag_named(community, "Spring Musical").id)

      next_page = parsed_page.css("nav a[href*='page=2']").first
      expect(Rack::Utils.parse_nested_query(URI(next_page["href"]).query)["tag"]).to eq(tag_named(community, "Spring Musical").id.to_s)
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

  describe "the search page's tags" do
    it "lists the community's tags the viewer knows, by name, each leading to its memories, and none they don't" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, author, "Winter Fair")
      tagged_memory(community, author, "Boathouse")
      tagged_memory(community, author, "Ana's move", visibility: "only_me")
      sign_in(viewer)

      get workspace_search_path(community)

      expect(response).to have_http_status(:ok)
      expect(parsed_page.css("[data-search-tag] [data-tag-name]").map(&:text)).to eq([ "Boathouse", "Winter Fair" ])
      expect(parsed_page.text).not_to include("Ana's move")
    end

    it "leaves out a word only on a part of a memory the viewer can't see" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      community_memory(community, author, visibility: "only_me").resources.first.tag_with("Ana's move", by: author)
      tagged_memory(community, author, "Boathouse")
      sign_in(viewer)

      get workspace_search_path(community)

      expect(parsed_page.css("[data-search-tag] [data-tag-name]").map(&:text)).to eq([ "Boathouse" ])
    end

    it "offers a guest the tags on what was opened to them, and none of the rest" do
      community = lakeside
      author = member_in(community)
      guest = member_in(community, :viewer)
      tagged_memory(community, author, "Harbor Day", visible_to_guests: true)
      tagged_memory(community, author, "Boathouse")
      sign_in(guest)

      get workspace_search_path(community)

      expect(parsed_page.css("[data-search-tag] [data-tag-name]").map(&:text)).to eq([ "Harbor Day" ])
    end

    it "keeps the most used in sight and folds the others away, each by name" do
      stub_const("Workspaces::SearchesController::TAGS_IN_SIGHT", 2)
      community = lakeside
      author = member_in(community)
      { "Winter Fair" => 2, "Boathouse" => 2, "Prom" => 1, "Harbor Day" => 1 }.each { |name, times| times.times { tagged_memory(community, author, name) } }
      sign_in(author)

      get workspace_search_path(community)

      folded = parsed_page.css("[data-search-tags] details [data-tag-name]").map(&:text)
      expect(folded).to eq([ "Harbor Day", "Prom" ])
      expect(parsed_page.css("[data-search-tag] [data-tag-name]").map(&:text) - folded).to eq([ "Boathouse", "Winter Fair" ])
      expect(parsed_page.at_css("[data-search-tags] summary").text.squish).to eq(I18n.t("workspaces.searches.show.more_tags", count: 2))
    end

    it "stays above what a search found" do
      community = lakeside
      author = member_in(community)
      tagged_memory(community, author, "Boathouse")
      sign_in(author)

      get workspace_search_path(community, q: "boathouse")

      expect(parsed_page.css("[data-search-tag], #search-results-heading").map(&:name)).to eq(%w[li h2])
    end

    it "asks the database the same number of questions for many tags as for one" do
      community = lakeside
      author = member_in(community)
      tagged_memory(community, author, "Boathouse")
      sign_in(author)
      one = selects_for(workspace_search_path(community))
      %w[Prom 1998 Harbor\ Day].each { |name| tagged_memory(community, author, name) }

      expect(selects_for(workspace_search_path(community))).to eq(one)
    end
  end

  describe "searching" do
    it "finds memories by their words among those the viewer can see, and lands on the results" do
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
      heading = parsed_page.at_css("#search-results-heading")
      expect([ heading.text.squish, heading["tabindex"], heading.key?("autofocus") ]).to eq([ "1 memory with “regatta”", "-1", true ])
    end

    it "shows each with when and where, its title, its picture and the words that matched, marked", :photos do
      community = lakeside
      memory = carnival(community, person_in(community, "Ana", "Ruiz"), body: "The snow lion had a <b>real</b> scarf.")
      photo = photo_on(memory, by: memory.author, alt_text: "The lion")
      sign_in(member_in(community))

      get workspace_search_path(community, q: "SNOW")

      row = parsed_page.at_css("[data-memory-card='#{memory.id}']")
      expect(row.at_css("h3").text.squish).to eq("Winter Carnival from Ana Ruiz")
      expect(row.at_css("[data-memory-when-where]").text.squish).to include("Winter 1987", "The pond")
      expect(%w[src alt].map { |name| row.at_css("img")[name] }).to eq([ memory_photo_path(photo, size: "small"), "The lion" ])
      expect(row.at_css("[data-search-line]").text.squish).to eq("The snow lion had a <b>real</b> scarf.")
      expect(row.css("mark").map(&:text)).to eq([ "snow" ])
    end

    it "says when the words are someone else's or a photo's, and shows the opening ones when the title matched" do
      community = lakeside
      author = member_in(community)
      memory = carnival(community, author, body: "It froze early.")
      memory.add_reflection(by: member_in(community), body: "We lost a skate.")
      sign_in(member_in(community))
      line = ->(query) { get(workspace_search_path(community, q: query)) && parsed_page.at_css("[data-search-line]").text.squish }

      expect(line.call("skate")).to eq("How others remember it: We lost a skate.")
      expect(line.call("carnival")).to eq("It froze early.")
    end

    it "keeps what a content warning covers off the page, though it matched" do
      community = lakeside
      author = member_in(community)
      warned = carnival(community, author, body: "The ice gave way.")
      warned.resources.first.update!(content_warning: "An accident")
      beside = community_memory(community, author, body: "Dinner.")
      beside.add_reflection(by: member_in(community), body: "The ice again.").update!(content_warning: "An accident")
      sign_in(member_in(community))

      get workspace_search_path(community, q: "ice")

      expect(memories_listed).to eq([ beside.id, warned.id ])
      rows = parsed_page.css("[data-memory-card]").map(&:text)
      expect(rows.join).not_to match(/gave way|again|Winter Carnival|1987/)
      expect(rows.first).to include("Dinner.")
      expect(rows.last).to include(I18n.t("workspaces.memories.content_warning", label: "An accident"))
    end

    it "finds an anonymous memory by its words without its author's name, and never by that name" do
      community = lakeside
      cleo = person_in(community, "Cleo", "Marsh")
      viewer = person_in(community, "Ana", "Ruiz")
      anonymous = community_memory(community, cleo, body: "The regatta, in the rain.", anonymous: true)
      sign_in(viewer)

      get workspace_search_path(community, q: "regatta")
      by_words = [ memories_listed, response.body.include?("Cleo") ]
      get workspace_search_path(community, q: "Cleo Marsh")

      expect(by_words).to eq([ [ anonymous.id ], false ])
      expect(memories_listed).to be_empty
    end

    it "leads a member to the page of someone whose name matches, and never to what they shared without it" do
      community = lakeside
      cleo = person_in(community, "Cléo", "Marsh", arrived_year: 1985, left_year: 1989)
      person_in(community, "Tomas", "Cleaver")
      community_memory(community, cleo, body: "The regatta.", anonymous: true)
      sign_in(person_in(community, "Ana", "Ruiz"))

      get workspace_search_path(community, q: "cleo")

      people = parsed_page.css("[data-found-person]")
      expect(people.css("span:not([data-initials])").map(&:text)).to eq([ "Cléo Marsh", "Here 1985 to 1989" ])
      expect(people.at_css("a")["href"]).to eq(workspace_person_path(community, membership_of(cleo, community)))
      expect(memories_listed).to be_empty
      expect(parsed_page.css("[autofocus]").map { it.text.squish }).to eq([ "People (1 with “cleo” in their name)" ])
    end

    it "matches a name from the start of a part of it, and shows a few with the way to everyone" do
      stub_const("Workspaces::SearchesController::PEOPLE_SHOWN", 2)
      community = lakeside
      [ %w[Ana Snowden], %w[Snow Lee], %w[Ben Snow], %w[Dee Winsnow] ].each { |name| person_in(community, *name) }
      sign_in(member_in(community))

      get workspace_search_path(community, q: "snow")

      expect(parsed_page.css("[data-found-person] a > span:not([data-initials])").map(&:text)).to eq([ "Ana Snowden", "Ben Snow" ])
      expect(parsed_page.at_css("[data-found-people]").css("a").last["href"]).to eq(workspace_people_path(community))
    end

    it "starts a part of a name after a space, a hyphen or an apostrophe, and nowhere else" do
      community = lakeside
      [ %w[Anne-Marie Holt], [ "Cleo", "O’Neil" ], %w[Rosemarie Winsnow], %w[Oneida Snow] ].each { |name| person_in(community, *name) }
      sign_in(person_in(community, "Ana", "Ruiz"))
      people = lambda do |query|
        get workspace_search_path(community, q: query)
        parsed_page.css("[data-found-person] a > span:not([data-initials])").map(&:text)
      end

      expect(people.call("marie")).to eq([ "Anne-Marie Holt" ])
      expect(people.call("o'neil")).to eq([ "Cleo O’Neil" ])
      expect(people.call("neil")).to eq([ "Cleo O’Neil" ])
      expect(people.call("snow")).to eq([ "Oneida Snow" ])
    end

    it "finds no one for a guest, nor anyone who left or is in another community" do
      community = lakeside
      person_in(community, "Cleo", "Marsh").then { membership_of(it, community).update_columns(discarded_at: Time.current) }
      person_in(lakeside(name: "Harbor Camp"), "Cleo", "Park")
      shown = lambda do |user|
        sign_in(user)
        get workspace_search_path(community, q: "cleo")
        parsed_page.css("[data-found-people]").size
      end

      expect(shown.call(person_in(community, "Ana", "Ruiz"))).to eq(0)
      person_in(community, "Cleo", "Lind")
      expect([ shown.call(person_in(community, "Ana", "Ruiz")), shown.call(person_in(community, "Ben", "Okafor", :viewer)) ]).to eq([ 1, 0 ])
    end

    it "asks for a longer search than one letter, as a status, and says when nothing matched" do
      community = lakeside
      viewer = member_in(community)
      sign_in(viewer)

      get workspace_search_path(community, q: "a")
      too_short = parsed_page.at_css("[data-search-note][role=status]").text.squish
      get workspace_search_path(community, q: "regatta")

      expect(too_short).to eq(I18n.t("workspaces.searches.show.too_short", count: Memory::Search::SHORTEST))
      expect(parsed_page.at_css("#search-results-heading").text.squish).to eq(I18n.t("workspaces.searches.show.none", query: "regatta"))
    end

    it "allows so many searches a minute, the follow picker's among them, then turns the next away" do
      community = lakeside
      viewer = member_in(community)
      sign_in(viewer)
      with_real_rate_limits
      half = Workspaces::SearchesController::SEARCHES_A_MINUTE / 2

      answered = Array.new(half) { get(workspace_search_path(community, q: "regatta")) && response.status } +
        Array.new(half) { get(workspace_follow_choices_path(community, q: "regatta"), headers: { "Turbo-Frame" => "follow-choices" }) && response.status }
      get workspace_search_path(community, q: "regatta")

      expect(answered.uniq).to eq([ 200 ])
      expect(response).to redirect_to(workspace_search_path(community))
      expect(flash[:alert]).to eq(I18n.t("workspaces.searches.show.rate_limited"))
      expect(get(workspace_search_path(community))).to eq(200)
    end

    it "asks the database the same number of questions for many matches as for one, reflections by others among them" do
      community = lakeside
      author = member_in(community)
      community_memory(community, author, body: "The regatta.").tag_with("Boathouse", by: author)
      sign_in(author)
      one = selects_for(workspace_search_path(community, q: "regatta"))
      4.times do
        memory = community_memory(community, author, body: "Another regatta.")
        memory.tag_with("Boathouse", by: author)
        memory.resources.create!(kind: "written_reflection", contributor: member_in(community), body: "The regatta, again.")
      end

      person_in(community, "Regatta", "Jones")

      expect(selects_for(workspace_search_path(community, q: "regatta"))).to eq(one)
    end
  end

  describe "who is answered how" do
    it "sends the address Browse had to the search page" do
      community = lakeside
      sign_in(member_in(community))

      get "/workspaces/#{community.slug}/browse"

      expect(response).to redirect_to(workspace_search_path(community))
    end

    it "answers someone not in the community as for a community that isn't there, and asks someone signed out to sign in" do
      community = lakeside
      outsider = member_in(lakeside(name: "Harbor Camp"))
      paths = [ workspace_search_path(community), workspace_search_path(community, q: "regatta"), workspace_path(community, tag: 1) ]
      signed_out = paths.map { |path| get(path) && response.location }
      sign_in(outsider)

      answers = paths.map { |path| get(path) && [ response.location, flash[:alert] ] }

      expect(signed_out.uniq).to eq([ new_session_url ])
      expect(answers.uniq).to eq([ [ workspaces_url, I18n.t("workspaces.not_found") ] ])
    end

    it "answers a malformed tag as not found, like one that never was" do
      community = lakeside
      sign_in(member_in(community))

      get workspace_path(community, tag: "not-a-number")

      expect([ response.status, flash[:alert] ]).to eq([ 302, I18n.t("errors.not_found") ])
    end

    it "browses, filters and searches in an archived community, which is read-only, not closed" do
      community = lakeside
      author = member_in(community)
      tagged_memory(community, author, "Boathouse")
      community.archive!
      sign_in(author)

      statuses = [ workspace_search_path(community), workspace_search_path(community, q: "regatta"),
                   workspace_path(community, tag: tag_named(community, "Boathouse").id) ].map { |path| get(path) && response.status }

      expect(statuses).to eq([ 200, 200, 200 ])
    end
  end
end
