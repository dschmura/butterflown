require "rails_helper"

RSpec.describe Memory, ".purge_deleted", type: :model, community_members: true do
  include PhotoHelpers

  # An author's shared memory in a community with a writer, a viewer and an admin.
  def cast(anonymous: false)
    community = create(:workspace, max_members: 30, anonymous_posting: anonymous)
    admin = member_in(community, :admin)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community", anonymous: anonymous)
    { community:, admin:, author:, writer: member_in(community), viewer: member_in(community), memory: }
  end

  def gone?(record) = !record.class.exists?(record.id)

  def deleted_long_ago(target)
    travel_to(91.days.ago) { target.discard! }
    target
  end

  it "purges a memory 90 days after its author deleted it, to the second" do
    cast => { memory: }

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
    cast => { community:, author: }
    old = travel_to(2.years.ago) { create(:memory, workspace: community, author: author, visibility: "only_me") }

    Memory.purge_deleted

    expect(gone?(old)).to be(false)
  end

  it "leaves a memory its author brought back between the sweep's read and its purge" do
    cast => { memory: }
    read_as_due = Memory.find(deleted_long_ago(memory).id)
    Memory.where(id: memory.id).update_all(discarded_at: nil)

    expect(Memory.purge_if_still_deleted(read_as_due, now: Time.current)).to be(false)
    expect(gone?(memory)).to be(false)
  end

  it "leaves a private memory left behind by a departed author, which has a purge of its own" do
    cast => { community:, writer: }
    left_behind = create(:memory, workspace: community, author: writer, visibility: "only_me")
    community.memberships.find_by!(user: writer).leave!

    travel(1.year) { Memory.purge_deleted }

    expect(gone?(left_behind)).to be(false)
  end

  it "keeps the deletion's date when the memory is deleted again, so the 90 days don't start over" do
    cast => { memory: }
    deleted_long_ago(memory)
    first = memory.reload.discarded_at

    memory.discard!

    expect(memory.reload.discarded_at).to eq(first)
    Memory.purge_deleted
    expect(gone?(memory)).to be(true)
  end

  it "reports a memory it can't purge and goes on to the next" do
    cast => { community:, author:, memory: }
    stuck = deleted_long_ago(memory)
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
    cast => { community:, admin:, author:, writer:, viewer:, memory: }
    reflection = memory.add_reflection(by: writer, body: "I was there")
    comments = [ Comment.create!(commentable: memory, author: viewer, body: "Yes"), Comment.create!(commentable: reflection, author: viewer, body: "And me") ]
    mention = memory.resources.first.mention(by: author, person: viewer)
    tagging = Tagging.create!(taggable: memory, tag: Tag.for("Prom", community: community), added_by: author)
    access = MemoryAccess.create!(memory: memory, user: viewer)
    hides = [ memory.hide_for!(viewer), reflection.hide_for!(admin) ]
    resources = memory.resources.to_a
    deleted_long_ago(memory)

    Memory.purge_deleted

    expect(resources.size).to eq(2)
    [ memory, *resources, *comments, mention, tagging, access, *hides ].each do |record|
      expect(gone?(record)).to be(true), "#{record.class.name} #{record.id}"
    end
  end

  it "leaves its photos to whoever added them, in no memory" do
    cast => { author:, writer:, memory: }
    [ author, writer ].each { |person| photo_on(memory, by: person) }
    deleted_long_ago(memory)

    perform_enqueued_jobs { Memory.purge_deleted }

    expect(MemoryResource.kind_photo.count).to eq(0)
    expect([ author, writer ].map { |person| person.photos.sole.image.download.present? }).to eq([ true, true ])
  end

  it "leaves a memory a writer kept from one of its reflections, with its own photo" do
    cast => { writer:, memory: }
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
    # The memory, a cruel reflection on it and a comment, each an item someone can flag.
    def flaggable_items
      cast.tap do |items|
        items[:reflection] = items[:memory].add_reflection(by: items[:writer], body: "Something cruel")
        items[:comment] = Comment.create!(commentable: items[:memory], author: items[:viewer], body: "Something else")
      end
    end

    def flag_each(community, *items) = items.map { |item| Flag.create!(flaggable: item, flagger: member_in(community), reason: "x") }

    it "keeps answered flags and requests, their reasons and their log, without the content" do
      flaggable_items => { community:, admin:, writer:, viewer:, memory:, reflection:, comment: }
      flags = flag_each(community, memory, reflection, comment)
      request = RemovalRequest.create!(memory_resource: reflection, requester: viewer, recipients: "admins", reason: "x")
      flags.each { |flag| flag.resolve!("kept", by: admin) }
      request.decide!("kept", by: admin)
      logged = ActivityLog.where(trackable: [ *flags, request ]).count
      deleted_long_ago(memory)

      Memory.purge_deleted

      expect(logged).to be_positive
      expect(flags.map { |flag| flag.reload.flaggable_id }).to all(be_nil)
      expect(flags.map(&:reason)).to all(eq("x"))
      expect(request.reload).to have_attributes(memory_resource_id: nil, resource_author: writer, reason: "x", outcome: "kept")
      expect(ActivityLog.where(trackable: [ *flags, request ]).count).to eq(logged)
    end

    it "settles each item still open as removed, in the purge, logged, so none is left open or escalated" do
      flaggable_items => { community:, viewer:, memory:, reflection:, comment: }
      flags = flag_each(community, memory, reflection, comment)
      request = RemovalRequest.create!(memory_resource: reflection, requester: viewer, recipients: "author", reason: "x")
      deleted_long_ago(memory)

      Memory.purge_deleted

      expect([ *flags, request ].map { |item| [ item.reload.open?, item.outcome ] }).to all(eq([ false, "removed" ]))
      expect(ActivityLog.where(trackable: flags, action: "flag.resolved").count).to eq(3)
      expect(ActivityLog.where(trackable: request, action: "removal_request.decided")).to exist
      expect { RemovalRequest.find_each(&:escalate_overdue!) }.not_to(change { request.reload.recipients })
    end

    it "leaves no log row pointing at the content, since none ever did" do
      cast => { community:, admin:, memory: }
      flag_each(community, memory).sole.resolve!("removed", by: admin)
      deleted_long_ago(memory)

      Memory.purge_deleted

      expect(ActivityLog.where(trackable_type: %w[Memory MemoryResource Comment])).to be_empty
      expect(ActivityLog.where(trackable_type: "Flag")).to exist
    end
  end

  describe "an anonymous memory's reveal" do
    it "keeps who was revealed and why, without the memory" do
      cast(anonymous: true) => { admin:, author:, viewer:, memory: }
      flag = Flag.create!(flaggable: memory, flagger: viewer, reason: "Threats")
      memory.reveal_author_to!(admin, reason: "Threats", through: flag)
      deleted_long_ago(memory)

      Memory.purge_deleted

      expect(AuthorReveal.sole).to have_attributes(memory_id: nil, revealed_author: author, reason: "Threats")
    end
  end
end
