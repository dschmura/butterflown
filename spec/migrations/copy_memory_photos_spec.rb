require "rails_helper"
require_relative "../../db/migrate/20261228230100_copy_memory_photos"

RSpec.describe CopyMemoryPhotos, :photos, community_members: true do
  include ActiveJob::TestHelper
  include PhotoHelpers

  def migrate(direction) = ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }

  def memory_photo(**)
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author, **)
  end

  it "gives each memory's photo a record of its contributor's, with the same files, opening for them" do
    part = memory_photo(alt_text: "The cast, bowing", taken_on: "1998-05-02", place: "Jones Hall")
    migrate(:down)
    blobs = ActiveStorage::Blob.count

    migrate(:up)

    photo = Photo.sole
    expect(photo).to have_attributes(owner: part.contributor, description: "The cast, bowing", taken_on: "1998-05-02", place: "Jones Hall")
    expect(photo).to be_ready_to_serve
    expect(photo.image.blob).to eq(part.photo.blob)
    expect(photo.original_bytes).to eq(jpeg_with_location)
    expect(part.reload.photo_id).to eq(photo.id)
    expect(ActiveStorage::Blob.count).to eq(blobs)
  end

  it "copies each photo once, however often it runs, and leaves written words alone" do
    memory_photo
    migrate(:down)

    2.times { migrate(:up) }

    expect(Photo.count).to eq(1)
    expect(MemoryResource.kind_written_reflection.where.not(photo_id: nil)).to be_empty
  end

  it "goes back without touching the memory's own photo or its files" do
    part = memory_photo

    perform_enqueued_jobs { migrate(:down) }

    expect(Photo.count).to eq(0)
    expect(MemoryResource.find(part.id)).to have_attributes(photo_id: nil, ready_to_serve?: true, original_bytes: jpeg_with_location)
  end

  it "won't go back while a photo is in no memory, since that would delete it" do
    part = memory_photo
    kept = part.owned_photo
    part.destroy!

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /1 photos are in no memory/)
    expect(Photo.sole).to eq(kept)
  end
end
