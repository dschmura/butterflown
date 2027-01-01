require "rails_helper"

RSpec.describe MemoryResource, "kept as its writer's own memory", type: :model, community_members: true, taking_part: true, word_files: true do
  include PhotoHelpers

  def keep(visibility: "only_me", reflection:) = reflection.keep_as_memory!(visibility: visibility)

  describe "when the original is deleted" do
    it "is offered to its writer alone" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      expect([ writer, author, viewer ].map { |user| reflection.keepable_by?(user) }).to eq([ true, false, false ])
    end

    it "becomes a new memory of theirs, in the same community, credited to them, only them by default" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      kept = keep(reflection:)

      expect(kept).to have_attributes(persisted?: true, author: writer, workspace: community, visibility: "only_me", anonymous: false)
      expect(kept.resources.map { |resource| [ resource.kind, resource.body, resource.contributor ] })
        .to eq([ [ "written_reflection", "I was in the pit band that night", writer ] ])
      expect(Memory.visible_to(writer)).to eq([ kept ])
      expect(Memory.visible_to(viewer)).to be_empty
    end

    it "follows from the original, a link shown only to someone who can see both" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      kept = keep(visibility: "community", reflection:)

      expect(kept.follows_memory_id).to eq(memory.id)
      expect(kept.follows_for(viewer)).to be_nil
      memory.update_columns(discarded_at: nil)
      expect(kept.follows_for(viewer)).to eq(memory)
      expect(memory.related_for(viewer)).to eq([ kept ])
    end

    it "shares it as they choose" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      expect(keep(visibility: "community", reflection:)).to have_attributes(visibility: "community")
      expect(Memory.visible_to(viewer).map(&:author)).to eq([ writer ])
    end

    it "uses the photos they added again, with their own details, and nobody else's" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      theirs = photo_on(memory, by: writer, alt_text: "The pit from the stage", taken_on: "May 1998", place: "The old gym", share_details: true)
      photo_on(memory, by: author, alt_text: "The author's own")
      photo_on(memory, by: viewer, alt_text: "Someone else's")

      photos = keep(reflection:).resources.select(&:kind_photo?)

      expect(photos.map { |photo| [ photo.alt_text, photo.taken_on, photo.place, photo.share_details, photo.contributor ] })
        .to eq([ [ "The pit from the stage", "May 1998", "The old gym", true, writer ] ])
      expect(photos.sole.owned_photo).to eq(theirs.owned_photo)
      expect(photos.sole.photo.blob).to eq(theirs.photo.blob)
      expect(writer.photos.count).to eq(1)
    end

    it "brings copies of the files they added beside it, one that failed excepted" do
      community = lakeside
      author, writer = member_in(community), member_in(community)
      memory = community_memory(community, author)
      reflection = memory.add_reflection(by: writer, body: "I steered.")
      letter, map, broken, theirs = [ writer, writer, writer, author ].map do |person|
        uploaded_into(community, by: person).tap { |file| memory.resources.create!(contributor: person, taken_on: "1998-05", place: "The pond", share_details: true, **file_part(file, caption: "Page")) }
      end
      [ letter, map, theirs ].each { |file| finish_preparing(file) }
      broken.reload.update_columns(state: "failed")
      memory.discard!

      kept = keep(reflection: reflection)

      copies = kept.resources.kind_file.flat_map { |part| files_named_in(part) }
      expect(copies.size).to eq(2)
      expect(copies).to all(have_attributes(uploader: writer))
      expect(copies & [ letter, map, theirs ]).to be_empty
      expect(kept.resources.kind_file.map { |part| part.word_file_descriptions.values.sole[:caption] }).to eq(%w[Page Page])
      expect(kept.resources.kind_file).to all(have_attributes(taken_on: "1998-05", place: "The pond", share_details: true))
    end

    it "keeps each photo and file in its place in the writing, one that failed excepted" do
      community = lakeside
      writer = member_in(community)
      memory = community_memory(community, member_in(community))
      reflection = memory.add_reflection(by: writer, body: "Before")
      photo = photo_on(memory, by: writer, alt_text: "The pit band")
      letter, lost = Array.new(2) { uploaded_into(community, by: writer) }
      file, failed = [ letter, lost ].map { |upload| memory.resources.create!(contributor: writer, **file_part(upload)) }
      finish_preparing(letter)
      lost.update_columns(state: "failed")
      markers = [ file, failed, photo ].map { |part| %(<action-text-attachment sgid="#{part.attachable_sgid}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>) }
      reflection.update!(words: "<p>Before.</p>#{markers.join("<p>Then.</p>")}<p>After.</p>")
      memory.discard!

      kept = keep(reflection: MemoryResource.find(reflection.id))

      written = kept.resources.kind_written_reflection.sole
      expect(written.placed_ids).to eq([ kept.resources.kind_file.sole.id, kept.resources.kind_photo.sole.id ])
      expect(written.body.squish).to eq("Before. Then. Then. After.")
    end

    it "leaves behind the original's text, mentions, tags and comments" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      mentioned = member_in(community)
      reflection.mention(by: writer, person: mentioned)
      Comment.create!(commentable: reflection, author: viewer, body: "Nice")
      Tagging.create!(taggable: reflection, tag: Tag.for("Band", community: community), added_by: writer)

      kept = keep(reflection:)

      expect(kept.resources.flat_map(&:mentions)).to be_empty
      expect([ Comment.where(memory: kept), Tagging.where(taggable: [ kept, *kept.resources ]) ]).to all(be_empty)
      expect(kept.resources.map(&:body)).to contain_exactly("I was in the pit band that night")
    end

    it "is kept once: the reflection then points at the memory it became, and isn't offered again" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      kept = keep(reflection:)

      expect(reflection.reload.kept_as_memory).to eq(kept)
      expect(reflection.keepable_by?(writer)).to be(false)
      expect { expect { keep(reflection:) }.to raise_error(MemoryResource::NotKeepable) }.not_to change(Memory, :count)
    end

    it "is offered again if they delete the memory it became, as the app deletes, or for good" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      keep(reflection:).discard!
      expect(reflection.reload.keepable_by?(writer)).to be(true)

      again = keep(reflection:)
      again.destroy!
      expect(reflection.reload.kept_as_memory_id).to be_nil
      expect(reflection.keepable_by?(writer)).to be(true)
    end

    it "refuses a writer whose preset can't post memories, even when no policy was asked" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      community.memberships.find_by!(user: writer).update!(preset: "reader")

      expect(reflection.keepable_by?(writer)).to be(false)
      expect { expect { keep(reflection:) }.to raise_error(MemoryResource::NotKeepable) }.not_to change(Memory, :count)
    end

    it "refuses, cleanly, in a community that takes no new memories" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      community.archive!

      expect(reflection.keepable_by?(writer)).to be(false)
      expect { expect { keep(reflection:) }.to raise_error(MemoryResource::NotKeepable) }.not_to change(Memory, :count)
    end

    it "refuses when the original comes back between the offer and the keep, and makes nothing" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      offered = reflection.keepable_by?(writer)
      memory.undiscard!

      expect(offered).to be(true)
      expect { expect { keep(reflection:) }.to raise_error(MemoryResource::NotKeepable) }.not_to change(Memory, :count)
      expect(reflection.reload.kept_as_memory_id).to be_nil
    end

    it "refuses a visibility that isn't one, and makes nothing" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      expect { expect { keep(visibility: "everyone", reflection:) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
        expect(error.record.errors).to be_added(:visibility, :inclusion, value: "everyone")
      } }.not_to change(Memory, :count)
      expect(reflection.reload.kept_as_memory_id).to be_nil
    end

    it "gives a photo without a record of its own one, and uses that" do
      community = create(:workspace, max_members: 30)
      author, writer = Array.new(2) { member_in(community) }
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      theirs = photo_on(memory, by: writer, alt_text: "The pit from the stage")
      theirs.update_columns(photo_id: nil)
      ActiveStorage::Attachment.where(record_type: "Photo").delete_all
      Photo.delete_all
      memory.discard!

      kept = keep(reflection:).resources.find(&:kind_photo?)

      expect([ kept.photo_id, theirs.reload.photo_id ]).to eq([ writer.photos.sole.id ] * 2)
      expect(writer.photos.sole.description).to eq("The pit from the stage")
    end

    it "leaves out a photo of theirs that moderation hid" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      photo_on(memory, by: writer, alt_text: "Shown").then { nil }
      photo_on(memory, by: writer, alt_text: "Hidden").hide!

      expect(keep(reflection:).resources.select(&:kind_photo?).map(&:alt_text)).to eq([ "Shown" ])
    end

    it "keeps the memory it became when the original is destroyed, with the reflection" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
      memory.discard!

      kept = keep(reflection:)
      memory.destroy!

      expect(MemoryResource.exists?(reflection.id)).to be(false)
      expect(Memory.find(kept.id).resources.map(&:body)).to eq([ "I was in the pit band that night" ])
    end
  end

  it "is offered when the author withdraws the memory from them, to them alone" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

    memory.update!(visibility: "only_me")

    expect([ writer, author, viewer ].map { |user| reflection.keepable_by?(user) }).to eq([ true, false, false ])
  end

  it "isn't offered while they can still see the original" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

    expect(reflection.keepable_by?(writer)).to be(false)
    expect { expect { keep(reflection:) }.to raise_error(MemoryResource::NotKeepable) }.not_to change(Memory, :count)
  end

  # Question 74: offered whatever took the original from them, and it looks the same whatever the reason.
  describe "when a block or a removal for cause takes the original from them" do
    it "is offered when the author blocked the writer, which hides the original" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      Block.create!(workspace: community, blocker: author, blocked: writer)

      expect(reflection.original_withdrawn_for?(writer)).to be(true)
      expect(reflection.keepable_by?(writer)).to be(true)
    end

    it "is offered when the author's block is an everywhere block" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      elsewhere = create(:workspace)
      [ writer, author ].each { |user| create(:membership, workspace: elsewhere, user: user) }
      Block.create!(workspace: elsewhere, blocker: author, blocked: writer, everywhere: true)

      expect(reflection.keepable_by?(writer)).to be(true)
    end

    it "is offered when the writer blocked the author" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      Block.create!(workspace: community, blocker: writer, blocked: author)

      expect(reflection.keepable_by?(writer)).to be(true)
    end

    it "isn't offered for a block between other people" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      Block.create!(workspace: community, blocker: viewer, blocked: writer)
      Block.create!(workspace: community, blocker: writer, blocked: viewer)
      Block.create!(workspace: community, blocker: author, blocked: viewer)

      expect(reflection.keepable_by?(writer)).to be(false)
    end

    it "isn't offered for the writer's block in another community" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      elsewhere = create(:workspace)
      [ writer, author ].each { |user| create(:membership, workspace: elsewhere, user: user) }
      Block.create!(workspace: elsewhere, blocker: writer, blocked: author)

      expect(reflection.keepable_by?(writer)).to be(false)
    end

    it "is offered when the writer's block, made in another community, is an everywhere block" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      elsewhere = create(:workspace)
      [ writer, author ].each { |user| create(:membership, workspace: elsewhere, user: user) }
      Block.create!(workspace: elsewhere, blocker: writer, blocked: author, everywhere: true)

      expect(reflection.keepable_by?(writer)).to be(true)
    end

    it "is offered when the author was removed for cause, which hides their named original" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      community.memberships.find_by!(user: author).remove_for_cause!(by: member_in(community, :admin), reason: "Harassment")

      expect(reflection.keepable_by?(writer)).to be(true)
      expect { keep(reflection:) }.to change(Memory, :count).by(1)
    end

    it "keeps the same offer whatever the reason, so it never says why the original went" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      reasons = {
        deleted: -> { memory.discard! },
        withdrawn: -> { memory.update!(visibility: "only_me") },
        blocked: -> { Block.create!(workspace: community, blocker: author, blocked: writer) },
        removed_for_cause: -> { community.memberships.find_by!(user: author).remove_for_cause!(by: member_in(community, :admin), reason: "x") }
      }
      offers = reasons.transform_values do |reason|
        reason.call
        offer = [ reflection.reload.keepable_by?(writer), ReflectionPolicy.new(writer, reflection).tap { Current.workspace = community }.keep_as_memory? ]
        Memory.find(memory.id).update_columns(discarded_at: nil, visibility: "community")
        Block.delete_all
        community.memberships.find_by!(user: author).update_columns(departure: nil, discarded_at: nil)
        offer
      end

      expect(offers.values.uniq).to eq([ [ true, true ] ])
    end
  end

  describe "when the writer hid the original for themselves" do
    it "isn't offered: a hide of their own isn't the original going" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      memory.hide_for!(writer)

      expect(reflection.keepable_by?(writer)).to be(false)
      expect { keep(reflection:) }.to raise_error(MemoryResource::Keeping::NotKeepable)
    end
  end

  describe "when moderation hid something" do
    it "isn't offered while moderation holds the whole original, whatever else took it" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      Flag.hide_directly!(memory, by: member_in(community, :admin), reason: "Shows an address")
      memory.discard!

      expect(reflection.keepable_by?(writer)).to be(false)
      expect { expect { keep(reflection:) }.to raise_error(MemoryResource::NotKeepable) }.not_to change(Memory, :count)
    end

    it "isn't offered when moderation hid the original's own words" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      memory.resources.first.hide!
      Block.create!(workspace: community, blocker: author, blocked: writer)

      expect(reflection.keepable_by?(writer)).to be(false)
    end

    it "is offered again once the admins answer the hold kept" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      flag = Flag.hide_directly!(memory, by: member_in(community, :admin), reason: "x")
      memory.discard!
      flag.resolve!("kept", by: member_in(community, :admin))

      expect(reflection.reload.keepable_by?(writer)).to be(true)
    end
  end

  it "isn't offered for a reflection moderation hid" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

    memory.discard!
    reflection.hide!

    expect(reflection.keepable_by?(writer)).to be(false)
  end

  it "isn't offered for a photo, or the author's own resource" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    memory.add_reflection(by: writer, body: "I was in the pit band that night")

    memory.discard!
    photo = photo_on(memory, by: writer)

    expect([ photo.keepable_by?(writer), memory.resources.first.keepable_by?(author) ]).to eq([ false, false ])
  end

  it "isn't offered once they have left the community" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

    memory.discard!
    community.memberships.find_by!(user: writer).leave!

    expect(reflection.keepable_by?(writer)).to be(false)
  end

  describe "on an anonymous original" do
    def original_in_sight?(memory:, writer:) = Memory.visible_to(writer).hiding_authors_blocked_by(writer).exists?(memory.id)

    it "isn't offered when the writer blocks the author, whose anonymous original stays in their sight" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      Block.create!(workspace: community, blocker: writer, blocked: author)

      expect(original_in_sight?(memory:, writer:)).to be(true)
      expect(reflection.keepable_by?(writer)).to be(false)
    end

    it "isn't offered when the writer blocks the author everywhere" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      elsewhere = create(:workspace)
      [ writer, author ].each { |user| create(:membership, workspace: elsewhere, user: user) }
      Block.create!(workspace: elsewhere, blocker: writer, blocked: author, everywhere: true)

      expect(reflection.keepable_by?(writer)).to be(false)
    end

    it "isn't offered when the writer blocked an anonymous author later removed for cause" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      Block.create!(workspace: community, blocker: writer, blocked: author)
      community.memberships.find_by!(user: author).remove_for_cause!(by: member_in(community, :admin), reason: "x")

      expect(original_in_sight?(memory:, writer:)).to be(true)
      expect(reflection.keepable_by?(writer)).to be(false)
    end

    it "is offered once its author deletes it, as for any original" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      writer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

      memory.discard!

      expect(reflection.keepable_by?(writer)).to be(true)
    end
  end

  # The offer must never appear while the original is in the writer's sight, or it would say something about
  # who wrote it or what they did.
  it "is never offered while the original is in the writer's sight, whatever happened" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")

    anonymous_community = create(:workspace, max_members: 30, anonymous_posting: true)
    cases = {
      named_and_shared: -> { [ memory, reflection ] },
      writer_blocked_anonymous_author: lambda {
        original = create(:memory, workspace: anonymous_community, author: create(:membership, workspace: anonymous_community).user,
          visibility: "community", anonymous: true)
        create(:membership, workspace: anonymous_community, user: writer) unless anonymous_community.memberships.exists?(user: writer)
        kept = original.add_reflection(by: writer, body: "I was there")
        Block.create!(workspace: anonymous_community, blocker: writer, blocked: original.author)
        [ original, kept ]
      }
    }
    cases.each do |name, setup|
      original, kept = setup.call
      in_sight = Memory.visible_to(writer).hiding_authors_blocked_by(writer).exists?(original.id)

      expect([ in_sight, kept.keepable_by?(writer) ]).to eq([ true, false ]), name.to_s
    end
  end
end
