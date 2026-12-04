require "rails_helper"

# Finding memories by their words: only inside what the viewer can see, matching what the page would show them.
# Words are encrypted, so a search reads the newest memories and matches as it goes. /docs/developer/browsing
RSpec.describe Memory::Search, :photos, type: :model, community_members: true, taking_part: true do
  def found(query, viewer:, community:) = Memory::Search.new(query, viewer: viewer, community: community).results

  it "finds memories by their words, ignoring case, accents and spacing, newest first" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    older = community_memory(community, author, body: "The spring regatta, in the rain.")
    newer = community_memory(community, author, body: "We sailed the Regátta  again.")
    community_memory(community, author, body: "The winter fair.")

    expect(found("regatta", viewer: viewer, community: community)).to eq([ newer, older ])
  end

  it "finds them by a reflection's words, a photo's caption or description, and a tag on what they can see" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    by_reflection = community_memory(community, author, body: "Dinner.")
    by_reflection.resources.create!(kind: "written_reflection", contributor: member_in(community), body: "The boathouse smelled of tar.")
    by_tag = community_memory(community, author, body: "Lunch.")
    by_tag.tag_with("Boathouse", by: author)
    by_caption = community.post_memory(author: author, visibility: "community",
      resources: [ { kind: "photo", photo: jpeg_upload, alt_text: "Two canoes", body: "Behind the boathouse" } ]).tap(&:save!)
    by_description = community.post_memory(author: author, visibility: "community",
      resources: [ { kind: "photo", photo: jpeg_upload, alt_text: "The boathouse door" } ]).tap(&:save!)

    expect(found("boathouse", viewer: viewer, community: community)).to contain_exactly(by_reflection, by_tag, by_caption, by_description)
  end

  it "never finds what the viewer can't see, a memory by someone they blocked, or one they hid for themselves" do
    community = lakeside
    author = member_in(community)
    blocked = member_in(community)
    viewer = member_in(community)
    community_memory(community, author, body: "The regatta.", visibility: "only_me")
    community_memory(community, blocked, body: "The regatta.")
    community_memory(community, author, body: "The regatta.").hide_for!(viewer)
    elsewhere = lakeside(name: "Harbor Camp")
    member_in(elsewhere, user: viewer)
    community_memory(elsewhere, member_in(elsewhere), body: "The regatta.")
    Block.create!(workspace: community, blocker: viewer, blocked: blocked)

    expect(found("regatta", viewer: viewer, community: community)).to be_empty
  end

  it "never matches the words of a reflection the viewer hid for themselves" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = community_memory(community, author, body: "Dinner.")
    reflection = memory.resources.create!(kind: "written_reflection", contributor: member_in(community), body: "The regatta.")
    reflection.hide_for!(viewer)

    expect(found("regatta", viewer: viewer, community: community)).to be_empty
  end

  it "never matches a name, which could say who wrote an anonymous memory" do
    community = lakeside
    cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Marsh"))
    viewer = member_in(community)
    community_memory(community, cleo, body: "The regatta.", anonymous: true)

    expect(found("Cleo", viewer: viewer, community: community)).to be_empty
  end

  it "finds nothing for a blank search or a single letter" do
    community = lakeside
    viewer = member_in(community)
    community_memory(community, viewer, body: "A day at the lake.")

    expect([ found(" ", viewer: viewer, community: community), found("a", viewer: viewer, community: community) ]).to all(be_empty)
  end

  it "reads only the newest memories, and says when it stopped there" do
    stub_const("Memory::Search::READS", 2)
    community = lakeside
    viewer = member_in(community)
    community_memory(community, viewer, body: "The first regatta.")
    community_memory(community, viewer, body: "Lunch.")
    newest = community_memory(community, viewer, body: "The last regatta.")
    search = Memory::Search.new("regatta", viewer: viewer, community: community)

    expect([ search.results, search.stopped_early? ]).to eq([ [ newest ], true ])
  end

  it "stops at a page of results, and says so" do
    stub_const("Memory::Search::SHOWN", 1)
    community = lakeside
    viewer = member_in(community)
    community_memory(community, viewer, body: "The first regatta.")
    newest = community_memory(community, viewer, body: "The last regatta.")
    search = Memory::Search.new("regatta", viewer: viewer, community: community)

    expect([ search.results, search.stopped_early? ]).to eq([ [ newest ], true ])
  end

  it "says it read everything when it did" do
    community = lakeside
    viewer = member_in(community)
    community_memory(community, viewer, body: "The regatta.")

    expect(Memory::Search.new("regatta", viewer: viewer, community: community).stopped_early?).to be(false)
  end
end
