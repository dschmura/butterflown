require "rails_helper"

RSpec.describe Memory, ".purge_deleted", type: :model, community_members: true do
  include PhotoHelpers

  let(:community) { create(:workspace, max_members: 30) }
  let(:author) { community_member }
  let(:writer) { community_member }
  let(:viewer) { community_member }
  let(:admin) { community_member(:admin) }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  def gone?(record) = !record.class.exists?(record.id)

  def deleted_long_ago(target = memory)
    travel_to(91.days.ago) { target.discard! }
    target
  end

  it "purges a memory 90 days after its author deleted it, to the second" do
    freeze_time do
      memory.discard!
      boundary = memory.discarded_at + 90.days

      Memory.purge_deleted(now: boundary - 1.second)
      expect(gone?(memory)).to be(false)

      Memory.purge_deleted(now: boundary)
      expect(gone?(memory)).to be(true)
    end
  end

  it "leaves memories nobody deleted, however old" do
    old = travel_to(2.years.ago) { create(:memory, workspace: community, author: author, visibility: "only_me") }

    Memory.purge_deleted

    expect(gone?(old)).to be(false)
  end

  it "leaves a memory its author brought back between the sweep's read and its purge" do
    deleted_long_ago
    allow(Memory).to receive(:transaction).and_wrap_original do |original, *args, &block|
      Memory.where(id: memory.id).update_all(discarded_at: nil)
      original.call(*args, &block)
    end

    Memory.purge_deleted

    expect(gone?(memory)).to be(false)
  end

  it "takes everything under it: resources, reflections, comments, mentions, tags, names and personal hides" do
    reflection = memory.add_reflection(by: writer, body: "I was there")
    comments = [ Comment.create!(commentable: memory, author: viewer, body: "Yes"), Comment.create!(commentable: reflection, author: viewer, body: "And me") ]
    mention = memory.resources.first.mention(by: author, person: viewer)
    tagging = Tagging.create!(taggable: memory, tag: Tag.for("Prom", community: community), added_by: author)
    access = MemoryAccess.create!(memory: memory, user: viewer)
    hides = [ memory.hide_for!(viewer), reflection.hide_for!(admin) ]
    deleted_long_ago

    Memory.purge_deleted

    expect([ memory, *memory.resources, reflection, *comments, mention, tagging, access, *hides ].map { |record| gone?(record) }).to all(be(true))
  end

  it "purges its photos' files from storage too" do
    photo = photo_on(memory, by: author)
    blob = photo.photo.blob
    deleted_long_ago

    perform_enqueued_jobs { Memory.purge_deleted }

    expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
    expect(blob.service.exist?(blob.key)).to be(false)
  end

  it "leaves a memory a writer kept from one of its reflections, with its own photo" do
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band")
    photo_on(memory, by: writer, alt_text: "The pit")
    memory.discard!
    kept = reflection.keep_as_memory!
    travel_to(91.days.from_now) do
      perform_enqueued_jobs { Memory.purge_deleted }

      expect(gone?(reflection)).to be(true)
      expect(Memory.find(kept.id).resources.map(&:kind)).to eq(%w[written_reflection photo])
      expect(kept.resources.find(&:kind_photo?).photo.download).to be_present
    end
  end

  it "keeps the moderation record, without the content" do
    reflection = memory.add_reflection(by: writer, body: "Something cruel")
    comment = Comment.create!(commentable: memory, author: viewer, body: "Something else")
    admin
    flags = [ memory, reflection, comment ].map { |item| Flag.create!(flaggable: item, flagger: community_member, reason: "x") }
    request = RemovalRequest.create!(memory_resource: reflection, requester: viewer, recipients: "admins", reason: "x")
    flags.first.resolve!("kept", by: admin)
    logged = ActivityLog.where(trackable: flags.first).count
    deleted_long_ago

    Memory.purge_deleted

    expect(flags.map { |flag| flag.reload.flaggable_id }).to all(be_nil)
    expect(flags.map { |flag| flag.reload.reason }).to all(eq("x"))
    expect(request.reload).to have_attributes(memory_resource_id: nil, resource_author: writer, reason: "x")
    expect(ActivityLog.where(trackable: flags.first).count).to eq(logged)
  end

  it "keeps a reveal's record, without the memory" do
    anonymous_community = create(:workspace, max_members: 10, anonymous_posting: true)
    anonymous_author = create(:membership, workspace: anonymous_community).user
    anonymous = create(:memory, workspace: anonymous_community, author: anonymous_author, visibility: "community", anonymous: true)
    reveal_admin = create(:membership, :admin, workspace: anonymous_community).user
    flag = Flag.create!(flaggable: anonymous, flagger: create(:membership, workspace: anonymous_community).user, reason: "Threats")
    anonymous.reveal_author_to!(reveal_admin, reason: "Threats", through: flag)
    deleted_long_ago(anonymous)

    Memory.purge_deleted

    expect(AuthorReveal.sole).to have_attributes(memory_id: nil, revealed_author: anonymous_author, reason: "Threats")
  end
end
