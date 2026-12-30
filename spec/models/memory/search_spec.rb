require "rails_helper"

# Finding memories by their words: only inside what the viewer can see, matching what the page would show them.
# Words are encrypted, so a search reads the newest memories and matches as it goes. /docs/developer/browsing
RSpec.describe Memory::Search, :photos, type: :model, community_members: true, taking_part: true do
  def found(query, viewer:, community:) = Memory::Search.new(query, viewer: viewer, community: community).results

  def search(query, viewer:, community:) = Memory::Search.new(query, viewer: viewer, community: community)

  def memory_at(time, community, author, body)
    travel_to(time) { community_memory(community, author, body: body) }
  end

  def reflection_on(memory, by:, body:) = memory.resources.create!(kind: "written_reflection", contributor: by, body: body)

  describe "matching" do
    it "finds memories by their words, ignoring case, accents and spacing, newest first" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      older = memory_at(2.days.ago, community, author, "The spring regatta, in the rain.")
      newer = memory_at(1.day.ago, community, author, "We sailed the Regátta  again.")
      community_memory(community, author, body: "The winter fair.")

      expect(found("regatta", viewer: viewer, community: community)).to eq([ newer, older ])
    end

    it "takes a straight or a curly apostrophe for the other, and marks it as written" do
      community = lakeside
      viewer = member_in(community)
      curly = community_memory(community, member_in(community), body: "It didn’t rain.")
      straight = community_memory(community, member_in(community), body: "We didn't mind.")

      expect(found("didn't", viewer: viewer, community: community)).to contain_exactly(curly, straight)
      expect(found("didn’t", viewer: viewer, community: community)).to contain_exactly(curly, straight)
      expect(search("didn't", viewer: viewer, community: community).line_for(curly).around("didn't").match).to eq("didn’t")
    end

    it "orders memories posted at the same moment newest id first" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      moment = 1.day.ago.change(usec: 0)
      first = memory_at(moment, community, author, "The regatta.")
      second = memory_at(moment, community, author, "The regatta again.")

      expect(found("regatta", viewer: viewer, community: community)).to eq([ second, first ])
    end

    it "finds them by a reflection's words, a photo's caption or description, and a tag on what they can see" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      by_reflection = community_memory(community, author, body: "Dinner.")
      reflection_on(by_reflection, by: member_in(community), body: "The boathouse smelled of tar.")
      by_tag = community_memory(community, author, body: "Lunch.")
      by_tag.tag_with("Boathouse", by: author)
      by_caption = community_memory(community, author, body: "Breakfast.")
      photo_on(by_caption, by: author, alt_text: "Two canoes", body: "Behind the boathouse")
      by_description = community_memory(community, author, body: "Supper.")
      photo_on(by_description, by: author, alt_text: "The boathouse door")

      expect(found("boathouse", viewer: viewer, community: community)).to contain_exactly(by_reflection, by_tag, by_caption, by_description)
    end

    it "never matches a name, which could say who wrote an anonymous memory" do
      community = lakeside
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Marsh"))
      viewer = member_in(community)
      community_memory(community, cleo, body: "The regatta.", anonymous: true)

      expect([ found("Cleo", viewer: viewer, community: community), found("regatta", viewer: viewer, community: community).size ])
        .to eq([ [], 1 ])
    end

    it "finds nothing for a blank search or a single letter, and something from two" do
      community = lakeside
      viewer = member_in(community)
      community_memory(community, viewer, body: "A day at the lake.")

      expect([ " ", "a", "la" ].map { |query| found(query, viewer: viewer, community: community).size }).to eq([ 0, 0, 1 ])
    end

    it "reads no more than the first 200 characters of what was typed" do
      community = lakeside
      viewer = member_in(community)

      expect(search("a" * 250, viewer: viewer, community: community).query.length).to eq(Memory::Search::LONGEST)
    end
  end

  describe "what it never finds" do
    it "a memory the viewer can't see, beside one they can" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      shared = community_memory(community, author, body: "The regatta.")
      community_memory(community, author, body: "The regatta.", visibility: "only_me")

      expect(found("regatta", viewer: viewer, community: community)).to eq([ shared ])
    end

    it "a memory by someone the viewer blocked, beside one by someone else" do
      community = lakeside
      author = member_in(community)
      blocked = member_in(community)
      viewer = member_in(community)
      shared = community_memory(community, author, body: "The regatta.")
      community_memory(community, blocked, body: "The regatta.")
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ shared ])
    end

    it "a memory by someone who blocked the viewer, beside one by someone else" do
      community = lakeside
      author = member_in(community)
      blocker = member_in(community)
      viewer = member_in(community)
      shared = community_memory(community, author, body: "The regatta.")
      community_memory(community, blocker, body: "The regatta.")
      Block.create!(workspace: community, blocker: blocker, blocked: viewer)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ shared ])
    end

    it "a memory they hid for themselves, beside one they didn't" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      shared = community_memory(community, author, body: "The regatta.")
      community_memory(community, author, body: "The regatta.").hide_for!(viewer)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ shared ])
    end

    it "another community's memory, beside one here" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      shared = community_memory(community, author, body: "The regatta.")
      elsewhere = lakeside(name: "Harbor Camp")
      member_in(elsewhere, user: viewer)
      community_memory(elsewhere, member_in(elsewhere), body: "The regatta.")

      expect(found("regatta", viewer: viewer, community: community)).to eq([ shared ])
    end

    it "the words of a reflection they hid for themselves, beside one they didn't" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      kept = community_memory(community, author, body: "Dinner.")
      reflection_on(kept, by: member_in(community), body: "The regatta.")
      hidden = community_memory(community, author, body: "Lunch.")
      reflection_on(hidden, by: member_in(community), body: "The regatta.").hide_for!(viewer)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ kept ])
    end

    it "a photo or its tag, once the reflection it came with is hidden by an admin or by them, beside one still there" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      kept, by_an_admin, by_them, tagged = Array.new(4) do
        by = member_in(community)
        memory = community_memory(community, author, body: "Dinner.")
        reflection = reflection_on(memory, by: by, body: "We were there.")
        photo_on(memory, by: by, alt_text: "The regatta")
        [ memory, reflection, by ]
      end
      tagged.first.resources.find_by!(kind: "photo").tag_with("Regatta", by: tagged.last)
      by_an_admin[1].hide!
      by_them[1].hide_for!(viewer)
      tagged[1].hide!

      expect(found("regatta", viewer: viewer, community: community)).to eq([ kept.first ])
    end

    it "the words of a reflection by someone they blocked, which the page folds away, beside one by someone else" do
      community = lakeside
      author = member_in(community)
      blocked = member_in(community)
      viewer = member_in(community)
      kept = community_memory(community, author, body: "Dinner.")
      reflection_on(kept, by: member_in(community), body: "The regatta.")
      folded = community_memory(community, author, body: "Lunch.")
      reflection_on(folded, by: blocked, body: "The regatta.")
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ kept ])
    end

    it "matches a reflection by someone they blocked only in another community, where that block holds" do
      community = lakeside
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = community_memory(community, author, body: "Dinner.")
      reflection_on(memory, by: writer, body: "The regatta.")
      elsewhere = lakeside(name: "Harbor Camp")
      [ writer, viewer ].each { |user| member_in(elsewhere, user: user) }
      Block.create!(workspace: elsewhere, blocker: viewer, blocked: writer)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ memory ])
    end

    it "keeps an anonymous memory's own words by someone they blocked, as leaving them out would name its author" do
      community = lakeside
      blocked = member_in(community)
      viewer = member_in(community)
      anonymous = community_memory(community, blocked, body: "The regatta.", anonymous: true)
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)

      expect(found("regatta", viewer: viewer, community: community)).to eq([ anonymous ])
    end
  end

  describe "the line it found" do
    def line(query, memory, viewer:) = search(query, viewer: viewer, community: memory.workspace).line_for(memory)

    it "is the memory's own words before a reflection's, a photo's or a tag, and says which it is" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author, body: "The boathouse at dawn.")
      reflection_on(memory, by: member_in(community), body: "The boathouse smelled of tar.")
      photo_on(memory, by: author, alt_text: "The tar barrel")
      memory.tag_with("Barrel races", by: author)
      viewer = member_in(community)

      found = %w[boathouse tar barrel races].map { |word| line(word, memory, viewer: viewer).then { [ it.from, it.text ] } }

      expect(found).to eq([ [ :words, "The boathouse at dawn." ], [ :reflection, "The boathouse smelled of tar." ],
                            [ :photo, "The tar barrel" ], [ :tag, "Barrel races" ] ])
    end

    it "is nothing when only the title, the date or the place matched, which stand beside it" do
      community = lakeside
      memory = carnival(community, member_in(community), body: "It froze early.")

      expect(line("pond", memory, viewer: member_in(community))).to be_nil
    end

    it "is never one a content warning covers, its own or one on something beside it" do
      community = lakeside
      author, writer, viewer = Array.new(3) { member_in(community) }
      memory = community_memory(community, author, body: "Dinner.")
      reflection_on(memory, by: writer, body: "The accident.").update!(content_warning: "An accident")
      photo_on(memory, by: writer, alt_text: "The ambulance").tag_with("Hospital", by: writer)

      found = %w[accident ambulance hospital].map { |word| [ found(word, viewer: viewer, community: community), line(word, memory, viewer: viewer) ] }

      expect(found.uniq).to eq([ [ [ memory ], nil ] ])
    end
  end

  describe "picking the words out of a line" do
    def picked(query, text, **) = Memory::Search::Line.new(from: :words, text: text).around(query, **).to_h.values

    it "finds them as written, whatever their case, accents and spacing" do
      expect(picked("regatta", "Our Regátta, again")).to eq([ "Our ", "Regátta", ", again" ])
      expect(picked("REGATTA", "The re\u0301gatta\u0301 ended")).to eq([ "The ", "re\u0301gatta\u0301", " ended" ])
      expect(picked("the  dock", "By the\n dock")).to eq([ "By ", "the dock", "" ])
      expect(picked("fi", "The \uFB01re")).to eq([ "The ", "\uFB01", "re" ])
    end

    it "cuts a long line to the words around them, at whole words" do
      text = "one two three four five six seven regatta eight nine ten eleven twelve"

      expect(picked("regatta", text, length: 30)).to eq([ "…six seven ", "regatta", " eight nine…" ])
      expect(picked("one", text, length: 12)).to eq([ "", "one", " two…" ])
    end
  end

  describe "how far it reads" do
    it "says it read everything when the memories it reads are all there are" do
      stub_const("Memory::Search::READS", 2)
      community = lakeside
      viewer = member_in(community)
      2.times { |n| memory_at((n + 1).days.ago, community, viewer, "The regatta #{n}.") }

      expect(search("regatta", viewer: viewer, community: community).stopped_early?).to be(false)
    end

    it "reads only the newest memories, and says when there were older ones it didn't read" do
      stub_const("Memory::Search::READS", 2)
      community = lakeside
      viewer = member_in(community)
      memory_at(3.days.ago, community, viewer, "The first regatta.")
      memory_at(2.days.ago, community, viewer, "Lunch.")
      newest = memory_at(1.day.ago, community, viewer, "The last regatta.")
      result = search("regatta", viewer: viewer, community: community)

      expect([ result.results, result.stopped_early? ]).to eq([ [ newest ], true ])
    end

    it "shows a page of matches and says when there are more" do
      stub_const("Memory::Search::SHOWN", 1)
      community = lakeside
      viewer = member_in(community)
      memory_at(2.days.ago, community, viewer, "The first regatta.")
      newest = memory_at(1.day.ago, community, viewer, "The last regatta.")
      result = search("regatta", viewer: viewer, community: community)

      expect([ result.results, result.stopped_early? ]).to eq([ [ newest ], true ])
    end

    it "doesn't say there are more when exactly a page matched" do
      stub_const("Memory::Search::SHOWN", 2)
      community = lakeside
      viewer = member_in(community)
      2.times { |n| memory_at((n + 1).days.ago, community, viewer, "The regatta #{n}.") }
      memory_at(3.days.ago, community, viewer, "Lunch.")

      expect(search("regatta", viewer: viewer, community: community).stopped_early?).to be(false)
    end

    it "doesn't say there are more when exactly a page matched in the first batch and the rest don't" do
      stub_const("Memory::Search::SHOWN", 2)
      stub_const("Memory::Search::BATCH", 2)
      community = lakeside
      viewer = member_in(community)
      memory_at(3.days.ago, community, viewer, "Lunch.")
      2.times { |n| memory_at((n + 1).hours.ago, community, viewer, "The regatta #{n}.") }

      expect(search("regatta", viewer: viewer, community: community).stopped_early?).to be(false)
    end

    it "finds matches across batches, in order" do
      stub_const("Memory::Search::BATCH", 2)
      community = lakeside
      viewer = member_in(community)
      oldest = memory_at(5.days.ago, community, viewer, "The first regatta.")
      memory_at(4.days.ago, community, viewer, "Lunch.")
      memory_at(3.days.ago, community, viewer, "Supper.")
      middle = memory_at(2.days.ago, community, viewer, "Another regatta.")
      newest = memory_at(1.day.ago, community, viewer, "The last regatta.")

      expect(found("regatta", viewer: viewer, community: community)).to eq([ newest, middle, oldest ])
    end
  end
end
