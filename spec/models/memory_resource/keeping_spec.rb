require "rails_helper"

RSpec.describe MemoryResource, "kept as its writer's own memory", type: :model, community_members: true do
  include PhotoHelpers

  let(:community) { create(:workspace, max_members: 30) }
  let(:author) { community_member }
  let(:writer) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let!(:reflection) { memory.add_reflection(by: writer, body: "I was in the pit band that night") }

  def keep(visibility: "only_me") = reflection.keep_as_memory!(visibility: visibility)

  describe "when the original is deleted" do
    before { memory.discard! }

    it "is offered to its writer alone" do
      expect([ writer, author, viewer ].map { |user| reflection.keepable_by?(user) }).to eq([ true, false, false ])
    end

    it "becomes a new memory of theirs, in the same community, credited to them, only them by default" do
      kept = keep

      expect(kept).to have_attributes(persisted?: true, author: writer, workspace: community, visibility: "only_me", anonymous: false)
      expect(kept.resources.map { |resource| [ resource.kind, resource.body, resource.contributor ] })
        .to eq([ [ "written_reflection", "I was in the pit band that night", writer ] ])
      expect(Memory.visible_to(writer)).to eq([ kept ])
      expect(Memory.visible_to(viewer)).to be_empty
    end

    it "shares it as they choose" do
      expect(keep(visibility: "community")).to have_attributes(visibility: "community")
      expect(Memory.visible_to(viewer).map(&:author)).to eq([ writer ])
    end

    it "brings along the photos they added, cleaned again, with their own details, and nobody else's" do
      theirs = photo_on(memory, by: writer, alt_text: "The pit from the stage", taken_on: "May 1998", place: "The old gym", share_details: true)
      photo_on(memory, by: author, alt_text: "The author's own")
      photo_on(memory, by: viewer, alt_text: "Someone else's")

      photos = keep.resources.select(&:kind_photo?)

      expect(photos.map { |photo| [ photo.alt_text, photo.taken_on, photo.place, photo.share_details, photo.contributor ] })
        .to eq([ [ "The pit from the stage", "May 1998", "The old gym", true, writer ] ])
      expect(photos.sole).to have_attributes(photo_cleaned_at: be_present)
      expect(photos.sole.photo.blob).not_to eq(theirs.photo.blob)
      expect(embedded_location?(photos.sole.photo.download)).to be(false)
    end

    it "leaves behind the original's text, mentions, tags and comments" do
      mentioned = community_member
      reflection.mention(by: writer, person: mentioned)
      Comment.create!(commentable: reflection, author: viewer, body: "Nice")
      Tagging.create!(taggable: reflection, tag: Tag.for("Band", community: community), added_by: writer)

      kept = keep

      expect(kept.resources.flat_map(&:mentions)).to be_empty
      expect([ Comment.where(memory: kept), Tagging.where(taggable: [ kept, *kept.resources ]) ]).to all(be_empty)
      expect(kept.resources.map(&:body)).not_to include(memory.resources.first.body)
    end

    it "is kept once: the reflection then points at the memory it became, and isn't offered again" do
      kept = keep

      expect(reflection.reload.kept_as_memory).to eq(kept)
      expect(reflection.keepable_by?(writer)).to be(false)
      expect { keep }.to raise_error(MemoryResource::NotKeepable)
    end

    it "is offered again if they delete the memory it became" do
      keep.destroy!

      expect(reflection.reload.kept_as_memory_id).to be_nil
      expect(reflection.keepable_by?(writer)).to be(true)
    end
  end

  it "is offered when the author withdraws the memory from them" do
    memory.update!(visibility: "only_me")

    expect(reflection.keepable_by?(writer)).to be(true)
  end

  it "isn't offered while they can still see the original" do
    expect(reflection.keepable_by?(writer)).to be(false)
    expect { keep }.to raise_error(MemoryResource::NotKeepable)
  end

  it "isn't offered when the original is out of sight only because its author blocked them" do
    Block.create!(workspace: community, blocker: author, blocked: writer)

    expect(reflection.keepable_by?(writer)).to be(false)
  end

  it "is still offered when the writer blocked the author, or someone else blocked the writer, and the author withdrew it" do
    Block.create!(workspace: community, blocker: writer, blocked: author)
    Block.create!(workspace: community, blocker: viewer, blocked: writer)
    memory.update!(visibility: "only_me")

    expect(reflection.keepable_by?(writer)).to be(true)
  end

  it "isn't offered when its author was removed for cause, unless the author had deleted it" do
    community.memberships.find_by!(user: author).remove_for_cause!(by: community_member(:admin), reason: "Harassment")

    expect(reflection.keepable_by?(writer)).to be(false)
    memory.discard!
    expect(reflection.keepable_by?(writer)).to be(true)
  end

  it "isn't offered for a reflection moderation hid" do
    memory.discard!
    reflection.hide!

    expect(reflection.keepable_by?(writer)).to be(false)
  end

  it "isn't offered for a photo, or the author's own resource" do
    memory.discard!
    photo = photo_on(memory, by: writer)

    expect([ photo.keepable_by?(writer), memory.resources.first.keepable_by?(author) ]).to eq([ false, false ])
  end

  it "isn't offered once they have left the community" do
    memory.discard!
    community.memberships.find_by!(user: writer).leave!

    expect(reflection.keepable_by?(writer)).to be(false)
  end

  it "goes once the deleted original is gone for good, with the reflection itself" do
    memory.discard!
    memory.destroy!

    expect(MemoryResource.exists?(reflection.id)).to be(false)
  end
end
