require "rails_helper"

# Deleting a photo for good takes it off every memory first, wherever its owner could change that memory themselves.
RSpec.describe Photo, "deleted for good", :photos, type: :model, community_members: true, taking_part: true do
  include PhotoHelpers

  def refused(photo)
    deleted = photo.delete_for_good

    expect(photo.errors.full_messages.sole).to include("wasn’t deleted")
    expect([ deleted, Photo.exists?(photo.id), photo.parts.reload.any? ]).to eq([ false, true, true ])
    photo.errors.details[:base].sole[:error]
  end

  it "goes from every memory in every community, image and original, and leaves the memories" do
    me = create(:user)
    parts = Array.new(2) do
      community = create(:workspace, max_members: 20)
      photo_on(community_memory(community, member_in(community, user: me)), by: me)
    end
    photo = parts.first.owned_photo
    parts.last.update_columns(photo_id: photo.id)
    files = [ photo.image.blob, photo.image_original.blob ]

    deleted = perform_enqueued_jobs { photo.delete_for_good }

    expect(deleted).to be(true)
    expect([ Photo.exists?(photo.id), MemoryResource.where(id: parts.map(&:id)).exists? ]).to eq([ false, false ])
    expect(Memory.where(id: parts.map(&:memory_id)).count).to eq(2)
    expect(stored?(*files)).to eq([ false, false ])
  end

  it "goes when no memory has it" do
    community = lakeside
    me = member_in(community)
    photo = photo_on(community_memory(community, me), by: me).tap(&:destroy!).owned_photo

    expect(photo.delete_for_good).to be(true)
    expect(Photo.count).to eq(0)
  end

  it "comes off someone else's memory, though its author has since withdrawn it" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, member_in(community))
    photo = photo_on(memory, by: me).owned_photo
    memory.update!(visibility: "only_me")

    expect(photo.delete_for_good).to be(true)
  end

  it "settles what is still open about it, as a deletion does" do
    community = lakeside
    me = member_in(community)
    part = photo_on(community_memory(community, me), by: me)
    items = [ flag_on(part, by: member_in(community)), admin_request_on(part, by: member_in(community)) ]

    expect(part.owned_photo.delete_for_good).to be(true)
    expect(items.map { |item| item.reload.outcome }).to all(eq("removed"))
  end

  it "stays while moderation holds the photo or the memory it is on" do
    community = lakeside
    me = member_in(community)
    admin = member_in(community, :admin)
    flagged = photo_on(community_memory(community, me), by: me)
    on_flagged = photo_on(community_memory(community, me), by: me)
    [ flagged, on_flagged.memory ].each { |item| flag_on(item, by: member_in(community)).hide_now!(by: admin) }

    expect([ flagged, on_flagged ].map { |part| refused(Photo.find(part.reload.photo_id)) }).to all(eq(:in_a_memory_that_cannot_change))
  end

  it "stays while moderation hides anything else of its owner's on the memory" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, me)
    photo = photo_on(memory, by: me).owned_photo
    flag_on(memory.resources.reload.find(&:kind_written_reflection?), by: member_in(community)).hide_now!(by: member_in(community, :admin))

    expect(refused(Photo.find(photo.id))).to eq(:in_a_memory_that_cannot_change)
  end

  it "stays in a community that is closed to changes" do
    community = lakeside
    me = member_in(community)
    photo = photo_on(community_memory(community, me), by: me).owned_photo
    community.update_columns(archived_at: Time.current)

    expect(refused(Photo.find(photo.id))).to eq(:in_a_memory_that_cannot_change)
  end

  it "follows the exit page once they have gone: 90 days to delete, and never after a removal for cause" do
    community = lakeside
    owner_in(community)
    me = member_in(community)
    photo = photo_on(community_memory(community, me), by: me).owned_photo
    gone = lambda do |departure, at|
      membership_of(me, community).update_columns(departure: departure, discarded_at: at)
      Photo.find(photo.id)
    end

    expect(refused(gone.call("left", 91.days.ago))).to eq(:in_a_memory_that_cannot_change)
    expect(refused(gone.call("removed_for_cause", 1.day.ago))).to eq(:in_a_memory_that_cannot_change)
    expect(gone.call("left", 89.days.ago).delete_for_good).to be(true)
  end

  it "stays while it is all its author has in a memory, until they delete the memory" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, me)
    photo = photo_on(memory, by: me).owned_photo
    memory.resources.reload.find(&:kind_written_reflection?).destroy!

    expect(refused(photo)).to eq(:all_there_is_in_a_memory)

    memory.discard!
    expect(Photo.find(photo.id).delete_for_good).to be(true)
  end

  it "stays while the writing beside it only places it, and goes once there are words or another photo" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, me)
    part = photo_on(memory, by: me)
    story = memory.resources.reload.find(&:kind_written_reflection?)
    placed = ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: part.attachable_sgid, "content-type": WrittenWords::MARKER)
    story.update!(words: placed)

    expect(refused(Photo.find(part.photo_id))).to eq(:all_there_is_in_a_memory)

    another = photo_on(memory, by: me)
    expect(Photo.find(another.photo_id).delete_for_good).to be(true)
    story.update!(words: "<p>One.</p>#{placed}")
    expect(Photo.find(part.photo_id).delete_for_good).to be(true)
  end

  it "comes off none of its memories when one of them can't change" do
    community = lakeside
    me = member_in(community)
    free, held = Array.new(2) { photo_on(community_memory(community, me), by: me) }
    held.update_columns(photo_id: free.photo_id)
    flag_on(held, by: member_in(community)).hide_now!(by: member_in(community, :admin))

    refused(Photo.find(free.photo_id))

    expect(MemoryResource.where(id: [ free.id, held.id ]).count).to eq(2)
  end
end
