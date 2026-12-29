require "rails_helper"

# The title, when and where an author gives the whole memory.
RSpec.describe Memory, "described by its author", :photos, type: :model, community_members: true, taking_part: true do
  def described_to(viewer, memory) = Memory.describe_for(viewer, [ memory ])[memory.id]

  it "keeps all three encrypted, and does without any of them" do
    community = lakeside
    author = member_in(community)

    memory = carnival(community, author, title: "  Winter   Carnival ").reload
    plain = community_memory(community, author)

    expect(memory).to have_attributes(title: "Winter Carnival", happened: "1987-24", place: "The pond")
    expect(%w[title happened place].map { |name| memory.ciphertext_for(name) }).not_to include("Winter Carnival", "1987-24", "The pond")
    expect(described_to(author, plain)).to be_nil
  end

  it "takes the form's when, clears it when emptied, and keeps the old one when refused" do
    community = lakeside
    memory = carnival(community, member_in(community))

    memory.update!(moment_attributes: { precision: "month", month: "5", year: "1997" })
    expect(memory.reload.happened).to eq("1997-05")

    expect(memory.update(moment_attributes: { precision: "year", year: "97" })).to be(false)
    expect(memory.errors).to be_added("moment.year", :not_a_year)
    expect(memory.reload.moment.to_s).to eq("May 1997")

    memory.update!(title: " ", place: "", moment_attributes: { precision: "year", year: "" })
    expect(memory.reload).to have_attributes(title: nil, happened: nil, place: nil)
  end

  it "keeps the year beside the date, whichever way the date is given, and lets it go with the date" do
    community = lakeside
    memory = carnival(community, member_in(community))
    expect(memory.reload.happened_year).to eq(1987)

    memory.update!(moment_attributes: { precision: "day", day: "1997-05-02" })
    expect(memory.reload.happened_year).to eq(1997)

    memory.update!(moment_attributes: { precision: "year", year: "1995", around: "1" })
    expect(memory.reload.happened_year).to eq(1995)

    memory.update!(moment_attributes: { precision: "year", year: "" })
    expect(memory.reload.happened_year).to be_nil
  end

  it "is found by its year only by someone who may see its date" do
    community = lakeside
    author, viewer = member_in(community), member_in(community)
    memory = carnival(community, author)
    other = carnival(community, author)
    other.update!(happened: "1997")
    found = -> { Memory.visible_to(viewer).happening_in(1987, viewer: viewer) }
    expect(found.call).to eq([ memory ])

    memory.resources.first.hide_for!(viewer)
    expect(found.call).to be_empty
    memory.resources.first.show_again_to!(viewer)
    memory.resources.first.hide!
    expect(found.call).to be_empty
    expect(Memory.visible_to(author).happening_in(1987, viewer: author)).to eq([ memory ])
  end

  it "keeps a title and a place to a length" do
    memory = lakeside.draft_memory(by: create(:user))
    memory.assign_attributes(title: "a" * 121, place: "a" * 201)

    memory.valid?

    expect(memory.errors).to be_added(:title, :too_long, count: 120)
    expect(memory.errors).to be_added(:place, :too_long, count: 200)
  end

  it "shows them only to someone who sees every part the author made" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = carnival(community, author)
    reflection = memory.add_reflection(by: member_in(community), body: "Me too.")

    reflection.hide!
    expect(described_to(viewer, memory)).to have_attributes(title: "Winter Carnival", happened: "Winter 1987", place: "The pond")

    memory.resources.first.hide!
    expect(described_to(viewer, memory)).to be_nil
    expect(described_to(author, memory)).to have_attributes(title: "Winter Carnival")
  end

  it "holds them back from someone who hid the author's words for themselves" do
    community = lakeside
    viewer = member_in(community)
    memory = carnival(community, member_in(community))

    memory.resources.first.hide_for!(viewer)

    expect(described_to(viewer, memory)).to be_nil
  end

  it "finds a memory by its title, its place or its year, never by a title the viewer isn't shown" do
    community = lakeside
    viewer = member_in(community)
    memory = carnival(community, member_in(community))
    found = ->(query) { Memory::Search.new(query, viewer: viewer, community: community).results }

    expect([ found.("carnival"), found.("the pond"), found.("1987") ]).to all(eq([ memory ]))

    memory.resources.first.hide!
    expect(found.("carnival")).to be_empty
  end

  it "asks the database the same number of questions for one memory as for five" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memories = Array.new(5) { carnival(community, author) }
    count = lambda do |some|
      asked = 0
      counter = ->(*, payload) { asked += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { Memory.describe_for(viewer, some) }
      asked
    end

    expect(count.(memories)).to eq(count.(memories.first(1)))
  end

  it "never takes them from the original when a reflection is kept as a memory" do
    community = lakeside
    writer = member_in(community)
    memory = carnival(community, member_in(community))
    reflection = memory.add_reflection(by: writer, body: "I remember the skates.")
    memory.discard!

    kept = reflection.reload.keep_as_memory!

    expect(kept).to have_attributes(title: nil, happened: nil, place: nil)
  end
end
