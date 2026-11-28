require "rails_helper"

RSpec.describe MemoryResource, "as a reflection", type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 30) }
  let(:author) { community_member }
  let(:writer) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let!(:reflection) { create(:memory_resource, memory: memory, contributor: writer, body: "I was in the pit band that night") }

  it "is someone else's written reflection on the memory, not the author's own resource" do
    expect([ reflection.reflection?, memory.resources.first.reflection? ]).to eq([ true, false ])
  end

  describe "when the author withdraws the memory" do
    before { memory.update!(visibility: "only_me") }

    it "stays with its writer, who keeps their own words but loses the original" do
      expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
      expect(Memory.visible_to(writer)).not_to include(memory)
      expect(reflection.original_withdrawn_for?(writer)).to be(true)
    end

    it "goes from everyone else" do
      expect(MemoryResource.visible_to(viewer)).to be_empty
    end

    it "comes back with the memory when it is shared again" do
      memory.update!(visibility: "community")

      expect(MemoryResource.visible_to(viewer)).to include(reflection)
      expect(reflection.original_withdrawn_for?(writer)).to be(false)
    end
  end

  it "stays with its writer when the author deletes the memory, as in a withdrawal" do
    memory.discard!

    expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
    expect(MemoryResource.visible_to(viewer)).to be_empty
  end

  it "keeps the writer's words, not a photo they added" do
    photo = build(:memory_resource, memory: memory, contributor: writer, kind: "photo")
    photo.photo.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "a.png", content_type: "image/png")
    photo.save!
    memory.update!(visibility: "only_me")

    expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
  end

  it "stays with its writer when the author blocks them later, without the original" do
    Block.create!(workspace: community, blocker: author, blocked: writer)

    expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
    expect(Memory.visible_to(writer)).not_to include(memory)
  end

  it "stays with its writer only while they are a member, in a community still open" do
    memory.update!(visibility: "only_me")
    community.memberships.find_by!(user: writer).leave!

    expect(MemoryResource.visible_to(writer)).to be_empty
  end

  it "doesn't keep a memory's other resources, or the author's own, in the writer's sight" do
    memory.update!(visibility: "only_me")

    expect(MemoryResource.visible_to(writer)).not_to include(memory.resources.first)
  end

  describe ".reflections_for" do
    let!(:other_memory) { create(:memory, workspace: community, author: author, visibility: "community") }
    let!(:other_reflection) { create(:memory_resource, memory: other_memory, contributor: writer) }
    let(:cleo) { community_member(mention_setting: "okay") }

    it "finds reflections as items of their own, and never the memories' own resources" do
      expect(MemoryResource.reflections_for(viewer)).to contain_exactly(reflection, other_reflection)
    end

    it "finds them by tag and by person on the reflection itself" do
      reflection.tag_with("Pit Band", by: writer)
      other_reflection.mention(person: cleo, by: writer)
      pit_band = Tag.find_by!(normalized_name: "pit band")

      expect(MemoryResource.reflections_for(viewer, tags: [ pit_band ])).to contain_exactly(reflection)
      expect(MemoryResource.reflections_for(viewer, mentioning: cleo)).to contain_exactly(other_reflection)
    end

    it "is never wider than the memory each is on" do
      other_memory.update!(visibility: "only_me")

      expect(MemoryResource.reflections_for(viewer)).to contain_exactly(reflection)
    end
  end
end
