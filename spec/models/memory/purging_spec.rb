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
    read_as_due = Memory.find(deleted_long_ago.id)
    Memory.where(id: memory.id).update_all(discarded_at: nil)

    expect(Memory.purge_if_still_deleted(read_as_due, now: Time.current)).to be(false)
    expect(gone?(memory)).to be(false)
  end

  it "leaves a private memory left behind by a departed author, which has a purge of its own" do
    left_behind = create(:memory, workspace: community, author: writer, visibility: "only_me")
    community.memberships.find_by!(user: writer).leave!

    travel(1.year) { Memory.purge_deleted }

    expect(gone?(left_behind)).to be(false)
  end

  it "keeps the deletion's date when the memory is deleted again, so the 90 days don't start over" do
    deleted_long_ago
    first = memory.reload.discarded_at

    memory.discard!

    expect(memory.reload.discarded_at).to eq(first)
    Memory.purge_deleted
    expect(gone?(memory)).to be(true)
  end

  it "reports a memory it can't purge and goes on to the next" do
    stuck = deleted_long_ago
    other = deleted_long_ago(create(:memory, workspace: community, author: author, visibility: "community"))
    allow(Memory).to receive(:purge_if_still_deleted).and_wrap_original do |original, target, **options|
      raise ActiveRecord::ActiveRecordError, "locked" if target.id == stuck.id

      original.call(target, **options)
    end
    allow(Rails.error).to receive(:report)

    Memory.purge_deleted

    expect(Rails.error).to have_received(:report).with(an_instance_of(ActiveRecord::ActiveRecordError), hash_including(context: { memory_id: stuck.id }))
    expect([ gone?(stuck), gone?(other) ]).to eq([ false, true ])
  end

  it "takes everything under it: resources, reflections, comments, mentions, tags, names and personal hides", :aggregate_failures do
    reflection = memory.add_reflection(by: writer, body: "I was there")
    comments = [ Comment.create!(commentable: memory, author: viewer, body: "Yes"), Comment.create!(commentable: reflection, author: viewer, body: "And me") ]
    mention = memory.resources.first.mention(by: author, person: viewer)
    tagging = Tagging.create!(taggable: memory, tag: Tag.for("Prom", community: community), added_by: author)
    access = MemoryAccess.create!(memory: memory, user: viewer)
    hides = [ memory.hide_for!(viewer), reflection.hide_for!(admin) ]
    resources = memory.resources.to_a
    deleted_long_ago

    Memory.purge_deleted

    expect(resources.size).to eq(2)
    [ memory, *resources, *comments, mention, tagging, access, *hides ].each do |record|
      expect(gone?(record)).to be(true), "#{record.class.name} #{record.id}"
    end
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

  describe "the moderation record" do
    let!(:admin) { community_member(:admin) }
    let(:reflection) { memory.add_reflection(by: writer, body: "Something cruel") }
    let(:comment) { Comment.create!(commentable: memory, author: viewer, body: "Something else") }

    it "keeps answered flags and requests, their reasons and their log, without the content" do
      flags = [ memory, reflection, comment ].map { |item| Flag.create!(flaggable: item, flagger: community_member, reason: "x") }
      request = RemovalRequest.create!(memory_resource: reflection, requester: viewer, recipients: "admins", reason: "x")
      flags.each { |flag| flag.resolve!("kept", by: admin) }
      request.decide!("kept", by: admin)
      logged = ActivityLog.where(trackable: [ *flags, request ]).count
      deleted_long_ago

      Memory.purge_deleted

      expect(logged).to be_positive
      expect(flags.map { |flag| flag.reload.flaggable_id }).to all(be_nil)
      expect(flags.map(&:reason)).to all(eq("x"))
      expect(request.reload).to have_attributes(memory_resource_id: nil, resource_author: writer, reason: "x", outcome: "kept")
      expect(ActivityLog.where(trackable: [ *flags, request ]).count).to eq(logged)
    end

    it "settles each item still open as removed, in the purge, logged, so none is left open or escalated" do
      flags = [ memory, reflection, comment ].map { |item| Flag.create!(flaggable: item, flagger: community_member, reason: "x") }
      request = RemovalRequest.create!(memory_resource: reflection, requester: viewer, recipients: "author", reason: "x")
      deleted_long_ago

      Memory.purge_deleted

      expect([ *flags, request ].map { |item| [ item.reload.open?, item.outcome ] }).to all(eq([ false, "removed" ]))
      expect(ActivityLog.where(trackable: flags, action: "flag.resolved").count).to eq(3)
      expect(ActivityLog.where(trackable: request, action: "removal_request.decided")).to exist
      expect { RemovalRequest.find_each(&:escalate_overdue!) }.not_to(change { request.reload.recipients })
    end

    it "leaves no log row pointing at the content, since none ever did" do
      Flag.create!(flaggable: memory, flagger: community_member, reason: "x").resolve!("removed", by: admin)
      deleted_long_ago

      Memory.purge_deleted

      expect(ActivityLog.where(trackable_type: %w[Memory MemoryResource Comment])).to be_empty
      expect(ActivityLog.where(trackable_type: "Flag")).to exist
    end
  end

  describe "an anonymous memory's reveal" do
    let(:community) { create(:workspace, max_members: 30, anonymous_posting: true) }
    let!(:admin) { community_member(:admin) }
    let(:memory) { create(:memory, workspace: community, author: author, visibility: "community", anonymous: true) }

    it "keeps who was revealed and why, without the memory" do
      flag = Flag.create!(flaggable: memory, flagger: viewer, reason: "Threats")
      memory.reveal_author_to!(admin, reason: "Threats", through: flag)
      deleted_long_ago

      Memory.purge_deleted

      expect(AuthorReveal.sole).to have_attributes(memory_id: nil, revealed_author: author, reason: "Threats")
    end
  end
end
