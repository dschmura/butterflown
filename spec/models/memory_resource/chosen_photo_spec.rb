require "rails_helper"

# A photo its contributor already has, used in another memory. See /docs/developer/memories.
RSpec.describe MemoryResource, "using one of its contributor's own photos", :photos, type: :model, community_members: true, taking_part: true do
  include PhotoHelpers

  def use(photo, on:, by:, **attrs) = described_class.create(memory: on, contributor: by, kind: "photo", photo_id: photo.id, **attrs)

  def photo_in_a_memory(community, author, **attrs)
    photo_on(community_memory(community, author), by: author, taken_on: "May 1998", place: "The pond", **attrs)
  end

  it "takes the photo's words and shares its files, storing nothing again" do
    community = lakeside
    me = member_in(community)
    first = photo_in_a_memory(community, me, alt_text: "Boats at the start")
    memory = community_memory(community, me)

    second = nil
    expect { second = use(first.owned_photo, on: memory, by: me) }.not_to change(ActiveStorage::Blob, :count)

    expect(second).to be_persisted
    second = described_class.find(second.id)
    expect(second).to have_attributes(alt_text: "Boats at the start", taken_on: "May 1998", place: "The pond", ready_to_serve?: true, share_details: false)
    expect([ second.photo.blob, second.photo_original.blob ]).to eq([ first.photo.blob, first.photo_original.blob ])
    expect(second.original_bytes).to eq(jpeg_with_location)
    expect([ me.photos.count, first.owned_photo.parts.count ]).to eq([ 1, 2 ])
  end

  it "keeps the files while either memory has the photo, or its owner does" do
    community = lakeside
    me = member_in(community)
    first = photo_in_a_memory(community, me)
    second = use(first.owned_photo, on: community_memory(community, me), by: me)

    perform_enqueued_jobs { [ first, second ].each { |part| described_class.find(part.id).destroy! } }

    expect(me.photos.sole.original_bytes).to eq(jpeg_with_location)
  end

  it "changes the description, date and place everywhere, and leaves each memory its caption" do
    community = lakeside
    me = member_in(community)
    first = photo_in_a_memory(community, me, body: "Flat calm")
    second = use(first.owned_photo, on: community_memory(community, me), by: me, body: "Race day")

    described_class.find(second.id).update!(alt_text: "Eight boats", taken_on: "June 1998", place: nil)

    expect(first.reload).to have_attributes(alt_text: "Eight boats", taken_on: "June 1998", place: nil, body: "Flat calm")
    expect(first.owned_photo).to have_attributes(description: "Eight boats", taken_on: "June 1998", place: nil)
    expect(described_class.connection.select_value("SELECT alt_text FROM memory_resources WHERE id = #{first.id}")).not_to include("Eight")
  end

  it "leaves the words as they are in a memory its owner can't change now" do
    community = lakeside
    me = member_in(community)
    held = photo_in_a_memory(community, me, alt_text: "Boats at the start")
    second = use(held.owned_photo, on: community_memory(community, me), by: me)
    flag_on(held, by: member_in(community)).hide_now!(by: member_in(community, :admin))

    described_class.find(second.id).update!(alt_text: "Nothing to see")

    expect(held.reload.alt_text).to eq("Boats at the start")
  end

  it "keeps a description while another memory shows the photo to anyone" do
    community = lakeside
    me = member_in(community)
    shared = photo_in_a_memory(community, me)
    draft = use(shared.owned_photo, on: community_memory(community, me, visibility: "only_me"), by: me)

    expect(draft.update(alt_text: "")).to be(false)
    expect(draft.errors.of_kind?(:alt_text, :needed_elsewhere)).to be(true)

    shared.memory.update!(visibility: "only_me")
    expect(draft.update(alt_text: "")).to be(true)
  end

  it "won't be chosen with its description taken off, while another memory shows it to anyone" do
    community = lakeside
    me = member_in(community)
    shared = photo_in_a_memory(community, me, alt_text: "Boats at the start")

    chosen = use(shared.owned_photo, on: community_memory(community, me, visibility: "only_me"), by: me, alt_text: "")

    expect(chosen.errors.of_kind?(:alt_text, :needed_elsewhere)).to be(true)
    expect(shared.reload.alt_text).to eq("Boats at the start")
  end

  it "refuses someone else's photo as one that is gone, and the same photo twice in a memory" do
    community = lakeside
    me, other = Array.new(2) { member_in(community) }
    theirs = photo_in_a_memory(community, other).owned_photo
    memory = community_memory(community, me)
    gone = Photo.new.tap { |photo| photo.id = 0 }

    refusals = [ theirs, gone ].map { |photo| use(photo, on: memory, by: me, alt_text: "Boats").errors.full_messages }

    expect(refusals.uniq).to eq([ [ I18n.t("activerecord.errors.models.memory_resource.attributes.photo.not_in_your_photos") ] ])
    mine = photo_on(memory, by: me).owned_photo
    expect(use(mine, on: memory, by: me).errors.of_kind?(:photo, :already_here)).to be(true)
    expect { described_class.insert!({ memory_id: memory.id, contributor_id: me.id, kind: "photo", photo_id: mine.id, created_at: Time.current, updated_at: Time.current }) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "never puts older words back over newer ones, once the memory that kept them can change again" do
    community = lakeside
    me = member_in(community)
    held = photo_in_a_memory(community, me, alt_text: "Boats at the start")
    second = use(held.owned_photo, on: community_memory(community, me), by: me)
    held.update_columns(hidden_at: Time.current)
    described_class.find(second.id).update!(alt_text: "Eight boats")
    held.update_columns(hidden_at: nil)

    described_class.find(held.id).update!(place: "The river")

    expect([ held, second ].map { |part| part.reload.slice("alt_text", "place").values }).to eq([ [ "Eight boats", "The river" ] ] * 2)
    expect(held.owned_photo).to have_attributes(description: "Eight boats", place: "The river")
  end

  it "stays deleted when a save that started earlier still has it" do
    community = lakeside
    me = member_in(community)
    part = photo_in_a_memory(community, me)
    earlier = described_class.find(part.id)
    part.owned_photo.delete_for_good

    earlier.update(alt_text: "Eight boats")

    expect(me.photos.count).to eq(0)
  end

  it "leaves the words as they are where its owner is no longer let in, or their words are hidden" do
    me = create(:user)
    left, blocking, hiding, home = Array.new(4) { create(:workspace, max_members: 20).tap { |community| member_in(community, user: me) } }
    author = member_in(blocking)
    memories = [ community_memory(left, me), community_memory(blocking, author), community_memory(hiding, me) ]
    photo = photo_in_a_memory(home, me, alt_text: "Boats at the start").owned_photo
    uses = memories.map { |memory| use(photo, on: memory, by: me) }
    membership_of(me, left).update_columns(departure: "left", discarded_at: 1.day.ago)
    Block.create!(workspace: blocking, blocker: author, blocked: me)
    flag_on(memories.last.resources.reload.find(&:kind_written_reflection?), by: member_in(hiding)).hide_now!(by: member_in(hiding, :admin))

    described_class.find(photo.parts.order(:id).first.id).update!(alt_text: "New words")

    expect(uses.map { |part| part.reload.alt_text }).to all(eq("Boats at the start"))
  end

  it "refuses the same photo chosen twice in one save" do
    community = lakeside
    me = member_in(community)
    chosen = [ { kind: "photo", photo_id: photo_in_a_memory(community, me).owned_photo.id } ] * 2

    memory = community.post_memory(author: me, visibility: "community", resources: chosen)

    expect(memory).not_to be_persisted
    expect(memory.errors.of_kind?(:base, :photo_twice)).to be(true)
  end

  it "doesn't count toward the ten a memory's form cleans at once" do
    community = lakeside
    me = member_in(community)
    first = photo_in_a_memory(community, me)
    photos = Array.new(11) { |number| photo_in_a_memory(community, me, alt_text: "Boat #{number}").owned_photo }

    memory = community.post_memory(author: me, visibility: "community", resources: [ first.owned_photo, *photos ].map { |photo| { kind: "photo", photo_id: photo.id } })

    expect(memory.errors.full_messages).to be_empty
    expect(memory.resources.reload.count).to eq(12)
  end
end
