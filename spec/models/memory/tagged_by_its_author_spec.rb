require "rails_helper"

# The tags on a memory's own form. See /docs/developer/tags.
RSpec.describe "Tagging a memory from its form", type: :model, community_members: true, taking_part: true do
  def post(community, author, **attrs)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The pond froze." } ], **attrs)
  end

  def tags_of(memory) = memory.reload.tags.map(&:name).sort

  it "adds the words typed, once each whatever their case, and those ticked" do
    community = lakeside
    author = member_in(community)
    earlier = post(community, author, tag_others: "Winter")

    memory = post(community, author, tag_marks: { earlier.tags.sole.id.to_s => "1" }, tag_others: "crew,  dorm  life, CREW, winter")

    expect(memory).to be_persisted
    expect(tags_of(memory)).to eq([ "Winter", "crew", "dorm life" ])
    expect(memory.taggings.map(&:added_by).uniq).to eq([ author ])
    expect(Tag.where(workspace: community).count).to eq(3)
  end

  it "takes off only what was shown ticked and is not now, and leaves one someone added meanwhile" do
    community = lakeside
    author = member_in(community)
    memory = post(community, author, visibility: "community", tag_others: "winter, crew")
    winter, crew = %w[winter crew].map { |name| Tag.find_by!(workspace: community, normalized_name: name) }
    memory.reload.tag_with("chapel", by: member_in(community))

    memory.reload.update!(tag_marks: { winter.id.to_s => "0", crew.id.to_s => "1" }, tag_others: "")

    expect(tags_of(memory)).to eq(%w[chapel crew])
  end

  it "doesn't put back one that was on it when the form opened and taken off meanwhile" do
    community = lakeside
    author = member_in(community)
    post(community, author, visibility: "community", tag_others: "crew")
    memory = post(community, author, visibility: "community", tag_others: "winter, crew")
    winter, crew = %w[winter crew].map { |name| Tag.find_by!(workspace: community, normalized_name: name) }
    memory.taggings.find_by!(tag: crew).destroy!

    memory.reload.update!(tag_marks: { winter.id.to_s => "kept", crew.id.to_s => "kept" }, tag_others: "")

    expect(tags_of(memory)).to eq(%w[winter])
  end

  it "leaves the tags alone when the form says nothing of them" do
    community = lakeside
    memory = post(community, member_in(community), tag_others: "winter")

    memory.reload.update!(title: "The pond")

    expect(tags_of(memory)).to eq(%w[winter])
  end

  it "adds nothing for a word its author can't know of" do
    community = lakeside
    hidden = post(community, member_in(community), visibility: "only_me", tag_others: "secret")

    memory = post(community, member_in(community), tag_marks: { hidden.tags.sole.id.to_s => "1" })

    expect(memory).to be_persisted
    expect(tags_of(memory)).to be_empty
  end

  it "refuses a word too long and more than a memory holds, saving nothing" do
    community = lakeside
    author = member_in(community)

    long = post(community, author, tag_others: "a" * 61)
    many = post(community, author, tag_others: (1..21).map { |n| "word #{n}" }.join(", "))

    expect(long.errors[:tag_others]).to eq([ "A tag can be up to 60 characters. Put a comma between tags." ])
    expect(many.errors[:tag_others]).to eq([ "A memory can hold 20 tags. Take some off." ])
    expect([ Memory.count, Tag.count ]).to eq([ 0, 0 ])
  end

  it "offers the memory's own tags first, then the words used most that its author can see" do
    community = lakeside
    author = member_in(community)
    2.times { post(community, author, tag_others: "crew") }
    post(community, author, tag_others: "chapel")
    memory = post(community, author, tag_others: "winter")

    expect(memory.reload.tags_offered.map(&:name)).to eq(%w[winter crew chapel])
    expect(memory.tags_offered.select { |tag| memory.tag_marked?(tag) }.map(&:name)).to eq(%w[winter])
  end
end
