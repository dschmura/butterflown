require "rails_helper"

RSpec.describe Tagging, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20, anonymous_posting: true) }
  let(:author) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  it "puts a community's word on a memory or one of its resources" do
    on_memory = memory.tag_with("Spring Musical", by: author)
    on_resource = memory.resources.first.tag_with("1998", by: viewer)

    expect([ on_memory, on_resource ]).to all(be_persisted)
    expect(memory.tags.map(&:name)).to eq([ "Spring Musical" ])
    expect(memory.resources.first.tags.map(&:name)).to eq([ "1998" ])
  end

  it "reuses the community's tag rather than making a second one" do
    memory.tag_with("Spring Musical", by: author)
    other = create(:memory, workspace: community, author: author, visibility: "community")

    other.tag_with("spring musical", by: author)

    expect(Tag.where(workspace: community).count).to eq(1)
  end

  it "puts a tag on a memory once" do
    memory.tag_with("Spring Musical", by: author)

    expect(memory.tag_with("Spring Musical", by: viewer)).not_to be_persisted
  end

  it "keeps a tag to its own community's memories" do
    foreign = Tag.named("Spring Musical", community: create(:workspace))

    expect(Tagging.new(tag: foreign, taggable: memory, added_by: author)).not_to be_valid
  end

  it "takes only a memory or a resource" do
    expect(Tagging.new(tag: Tag.named("x", community: community), taggable: author, added_by: author)).not_to be_valid
  end

  it "never lets anyone see a memory they couldn't already" do
    private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")
    private_memory.tag_with("Spring Musical", by: author)

    expect(Memory.visible_to(viewer)).not_to include(private_memory)
    expect(Tagging.visible_to(viewer)).to be_empty
  end

  it "is read only where its memory or resource can be seen" do
    shown = memory.tag_with("Spring Musical", by: author)
    hidden_resource = memory.resources.first.tap { |resource| resource.tag_with("1998", by: author) }
    hidden_resource.hide_for!(viewer)

    expect(Tagging.visible_to(viewer)).to contain_exactly(shown)
  end

  it "goes with its memory or resource" do
    memory.tag_with("Spring Musical", by: author)
    memory.resources.first.tag_with("1998", by: author)

    expect { memory.destroy! }.to change(described_class, :count).by(-2)
  end

  it "may go on an anonymous memory, without saying that its author added it" do
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

    by_author = anonymous.tag_with("Spring Musical", by: author)
    by_viewer = anonymous.tag_with("1998", by: viewer)

    expect(by_author).to be_persisted
    expect([ by_author.added_by_shown?, by_viewer.added_by_shown? ]).to eq([ false, true ])
    expect(memory.tag_with("x", by: author).added_by_shown?).to be(true)
  end
end
