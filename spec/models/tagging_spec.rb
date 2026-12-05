require "rails_helper"

RSpec.describe Tagging, type: :model, community_members: true do
  describe "#tag_with" do
    it "puts a community's word on a memory or one of its resources" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      on_memory = memory.tag_with("Spring Musical", by: author)
      on_resource = memory.resources.first.tag_with("1998", by: viewer)

      expect([ on_memory, on_resource ]).to all(be_persisted)
      expect(memory.tags.map(&:name)).to eq([ "Spring Musical" ])
      expect(memory.resources.first.tags.map(&:name)).to eq([ "1998" ])
    end

    it "reuses the community's tag rather than making a second one" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.tag_with("Spring Musical", by: author)
      other = create(:memory, workspace: community, author: author, visibility: "community")

      other.tag_with("spring musical", by: author)

      expect(Tag.where(workspace: community).count).to eq(1)
    end

    it "puts a tag on a memory once, whatever case it is typed in" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.tag_with("Spring Musical", by: author)

      expect(memory.tag_with("SPRING MUSICAL", by: viewer)).not_to be_persisted
      expect(memory.taggings.count).to eq(1)
    end

    it "answers an over-long name with an error, and plants nothing" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      tagging = memory.tag_with("x" * 61, by: author)

      expect(tagging).not_to be_persisted
      expect(tagging.errors).not_to be_empty
      expect(Tag.count).to eq(0)
    end

    it "takes the word someone else saved a moment before, when both save the same new word at once" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      raced = false
      allow(Tag).to receive(:for).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap do |tag|
          next if raced || tag.persisted?

          raced = true
          Tag.create!(workspace: community, name: "Spring Musical")
          tag.define_singleton_method(:valid?) { |*| true }
          tag.define_singleton_method(:save!) { |*| raise ActiveRecord::RecordNotUnique, "UNIQUE constraint failed: tags.normalized_name" }
        end
      end

      tagging = memory.tag_with("spring musical", by: author)

      expect(tagging).to be_persisted
      expect(memory.taggings.size).to eq(1)
      expect(Tag.where(workspace: community).pluck(:name)).to eq([ "Spring Musical" ])
      expect(memory.reload.tags.map(&:name)).to eq([ "Spring Musical" ])
    end

    it "takes the word someone else saved between finding none and checking the new one" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      raced = false
      allow(Tag).to receive(:for).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap do |tag|
          next if raced || tag.persisted?

          raced = true
          Tag.create!(workspace: community, name: "Spring Musical")
        end
      end

      tagging = memory.tag_with("spring musical", by: author)

      expect(tagging).to be_persisted
      expect(memory.taggings.size).to eq(1)
      expect(Tag.where(workspace: community).pluck(:name)).to eq([ "Spring Musical" ])
    end

    it "answers as already there when the same tag lands on it at the same moment" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      create(:tag, workspace: community, name: "1998")
      raced = false
      allow(Tag).to receive(:for).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap do
          next if raced

          raced = true
          expect(memory.tag_with("1998", by: viewer)).to be_persisted
        end
      end

      tagging = memory.tag_with("1998", by: author)

      expect(tagging).not_to be_persisted
      expect(tagging.errors.of_kind?(:tag_id, :taken)).to be(true)
      expect(memory.taggings.count).to eq(1)
    end

    it "holds up to #{Tagging::PER_ITEM} tags on a memory or a resource, and says so past that" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      Tagging::PER_ITEM.times { |n| memory.tag_with("Word #{n}", by: author) }

      over = memory.tag_with("One more", by: author)

      expect(over).not_to be_persisted
      expect(over.errors.of_kind?(:tag_id, :too_many)).to be(true)
      expect(memory.resources.first.tag_with("One more", by: author)).to be_persisted
    end

    it "plants no tag in the vocabulary when the tagging itself is refused" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.tag_with("Spring Musical", by: author)
      foreign = create(:memory, workspace: create(:workspace), visibility: "community")

      refused = foreign.tag_with("Planted Word", by: nil)

      expect(refused).not_to be_persisted
      expect(Tag.where(normalized_name: "planted word")).to be_empty
    end
  end

  it "keeps a tag to its own community's memories" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    foreign = create(:tag, workspace: create(:workspace), name: "Spring Musical")

    expect(Tagging.new(tag: foreign, taggable: memory, added_by: author)).not_to be_valid
  end

  it "takes only a memory or a resource" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = member_in(community)

    expect(Tagging.new(tag: create(:tag, workspace: community), taggable: author, added_by: author)).not_to be_valid
  end

  describe "and who can see" do
    it "never lets anyone see a memory shared with specific people they aren't among" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      outsider = member_in(community)

      named = create(:memory, workspace: community, author: author, visibility: "specific_people")
      named.accesses.create!(user: viewer)
      named.tag_with("Spring Musical", by: author)

      expect(Memory.visible_to(outsider)).not_to include(named)
      expect(Tagging.visible_to(outsider)).to be_empty
      expect(Tagging.visible_to(viewer).map(&:taggable)).to eq([ named ])
    end

    it "never keeps a memory in sight once its author narrows it" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.tag_with("Spring Musical", by: viewer)

      memory.update!(visibility: "only_me")

      expect(Memory.visible_to(viewer)).not_to include(memory)
      expect(Tagging.visible_to(viewer)).to be_empty
    end

    it "is read only where its memory or resource can be seen" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      shown = memory.tag_with("Spring Musical", by: author)
      memory.resources.first.tag_with("1998", by: author)
      memory.resources.first.hide_for!(viewer)

      expect(Tagging.visible_to(viewer)).to contain_exactly(shown)
    end
  end

  describe "when what it is on goes" do
    it "goes with its memory, and with its memory's resources" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.tag_with("Spring Musical", by: author)
      memory.resources.first.tag_with("1998", by: author)

      expect { memory.destroy! }.to change(described_class, :count).by(-2)
    end

    it "goes with a resource destroyed on its own" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      extra = create(:memory_resource, memory: memory, contributor: author)
      extra.tag_with("1998", by: author)

      expect { extra.destroy! }.to change(described_class, :count).by(-1)
    end

    it "goes with its community's vocabulary when the community is deleted" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.tag_with("Spring Musical", by: author)

      expect { Tag.where(workspace: community).delete_all }.to change(described_class, :count).by(-1)
    end

    it "stays out of sight while its memory is discarded, and answers safely without one" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      tagging = memory.tag_with("Spring Musical", by: author)
      memory.discard!

      expect(Tagging.visible_to(viewer)).to be_empty
      orphan = Tagging.new(tag: tagging.tag, taggable_type: "Memory", taggable_id: 0, added_by: author)
      expect(orphan.memory).to be_nil
      expect(orphan.added_by_shown?).to be(false)
      expect(orphan).not_to be_valid
    end
  end

  it "may go on an anonymous memory, without saying that its author added it" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

    by_author = anonymous.tag_with("Spring Musical", by: author)
    by_viewer = anonymous.tag_with("1998", by: viewer)

    expect(by_author).to be_persisted
    expect([ by_author.added_by_shown?, by_viewer.added_by_shown? ]).to eq([ false, true ])
    expect(memory.tag_with("x", by: author).added_by_shown?).to be(true)
  end
end
