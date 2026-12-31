require "rails_helper"

RSpec.describe MemoryResource, "and its contributor's own photo", :photos, type: :model, community_members: true do
  include PhotoHelpers

  def photo_in_a_memory(**)
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author, **)
  end

  it "is saved as theirs too, holding the same files" do
    part = nil

    expect { part = photo_in_a_memory(alt_text: "The cast, bowing", place: "Jones Hall") }.to change(ActiveStorage::Blob, :count).by(2)

    photo = part.contributor.photos.sole
    expect(part.owned_photo).to eq(photo)
    expect(photo).to have_attributes(description: "The cast, bowing", place: "Jones Hall", ready_to_serve?: true, original_bytes: jpeg_with_location)
    expect([ photo.image.blob, photo.image_original.blob ]).to eq([ part.photo.blob, part.photo_original.blob ])
  end

  it "is no longer named by the part once the save that made it is undone, so its file is asked for again" do
    part = nil

    MemoryResource.transaction do
      part = photo_in_a_memory
      raise ActiveRecord::Rollback
    end

    expect(Photo.count).to eq(0)
    expect(part).to have_attributes(new_record?: true, photo_id: nil, chosen_photo?: false)
    expect(part.photo.filename.to_s).to eq("stage.jpg")
  end

  it "stays named by a part that chose it when that save is undone" do
    used = photo_in_a_memory
    again = MemoryResource.new(memory: create(:memory, workspace: used.memory.workspace, author: used.contributor), contributor: used.contributor, kind: "photo", photo_id: used.photo_id)

    MemoryResource.transaction do
      again.save!
      raise ActiveRecord::Rollback
    end

    expect(again).to have_attributes(new_record?: true, photo_id: used.photo_id)
  end

  it "follows a change to the description, date or place" do
    part = photo_in_a_memory

    MemoryResource.find(part.id).update!(alt_text: "The band, tuning", taken_on: "1999", place: nil)

    expect(part.contributor.photos.sole).to have_attributes(description: "The band, tuning", taken_on: "1999", place: nil)
  end

  it "follows a new image" do
    part = photo_in_a_memory

    perform_enqueued_jobs { part.update!(photo: { io: StringIO.new(png_with_location), filename: "again.png", content_type: "image/png" }) }

    photo = part.contributor.photos.sole
    expect(photo.image.blob).to eq(MemoryResource.find(part.id).photo.blob)
    expect(photo.original_bytes).to eq(png_with_location)
    expect(ActiveStorage::Blob.count).to eq(2)
  end

  it "stays theirs, image and original, when the photo comes off the memory" do
    part = photo_in_a_memory

    perform_enqueued_jobs { MemoryResource.find(part.id).destroy! }

    photo = part.contributor.photos.sole
    expect(photo.parts).to be_empty
    expect(photo).to be_ready_to_serve
    expect(photo.image.download).to be_present
    expect(photo.original_bytes).to eq(jpeg_with_location)
  end

  it "stays theirs even when it had no record of its own yet" do
    part = photo_in_a_memory
    own = part.photo_id
    part.update_columns(photo_id: nil)
    Photo.find(own).destroy!

    perform_enqueued_jobs { MemoryResource.find(part.id).destroy! }

    expect(part.contributor.photos.sole.original_bytes).to eq(jpeg_with_location)
  end

  it "goes for good, files and all, once its contributor's account is deleted and no memory has it" do
    part = photo_in_a_memory
    files = [ part.photo.blob, part.photo_original.blob ]
    part.contributor.update_columns(deleted_at: Time.current)

    perform_enqueued_jobs { MemoryResource.find(part.id).destroy! }

    expect(Photo.count).to eq(0)
    expect(stored?(*files)).to eq([ false, false ])
  end

  it "loses its original with the memory's, when the contributor's account goes" do
    part = photo_in_a_memory
    original = part.photo_original.blob

    perform_enqueued_jobs { MemoryResource.find(part.id).let_the_original_go! }

    photo = part.contributor.photos.sole
    expect(photo).to be_ready_to_serve
    expect(photo).to have_attributes(original_content_type: nil, original_key_fingerprint: nil)
    expect(photo.image_original).not_to be_attached
    expect(original.service.exist?(original.key)).to be(false)
  end

  it "makes none for written words" do
    community = create(:workspace, max_members: 20)

    create(:memory, workspace: community, author: member_in(community), visibility: "community")

    expect(Photo.count).to eq(0)
  end
end
