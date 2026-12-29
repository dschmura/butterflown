require "rails_helper"

RSpec.describe Photo::Batch, :photos, type: :model do
  include PhotoHelpers

  def upload(name, bytes = jpeg_with_location, type: "image/jpeg")
    file = Tempfile.new(name, binmode: true).tap { |found| found.write(bytes) && found.rewind }
    ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: name, type: type)
  end

  it "adds each to the person's own, cleaned, with its original sealed, and in no memory" do
    me = create(:user)
    batch = described_class.new(owner: me, uploads: [ upload("boat.jpg"), upload("dock.png", png_with_location, type: "image/png") ])

    expect(batch.save).to be(true)

    expect(me.photos.in_no_memory.count).to eq(2)
    expect(me.photos).to all(be_ready_to_serve)
    expect(me.photos.map(&:original_bytes)).to contain_exactly(jpeg_with_location, png_with_location)
    expect(me.photos.map { |photo| embedded_location?(photo.image.download) }).to eq([ false, false ])
  end

  it "adds nothing to an account whose deletion finished while the photo was being cleaned" do
    me = create(:user)
    batch = described_class.new(owner: me, uploads: [ upload("boat.jpg") ])
    User.where(id: me.id).update_all(deleted_at: Time.current)

    expect(batch.save).to be(false)
    expect(Photo.count).to eq(0)
  end

  it "keeps the good ones when another is refused, and says which and why" do
    me = create(:user)
    batch = described_class.new(owner: me, uploads: [ upload("boat.jpg"), upload("notes.jpg", "not a picture") ])

    expect(batch.save).to be(false)

    expect(me.photos.count).to eq(1)
    expect(batch.refusals.sole).to have_attributes(name: "notes.jpg", reason: a_string_starting_with("The photo"))
  end

  it "stops at the allowance, the original counted with the copy, and stores nothing of what it refuses" do
    me = create(:user)
    described_class.new(owner: me, uploads: [ upload("boat.jpg") ]).save
    allow(Photo::Allowance).to receive(:bytes).and_return((Photo::Allowance.new(me).used * 2.5).to_i)

    batch = described_class.new(owner: me, uploads: [ upload("dock.jpg"), upload("lake.jpg") ])

    expect(batch.save).to be(false)
    expect(batch.refusals.sole).to have_attributes(name: "lake.jpg", reason: a_string_including("isn’t room"))
    expect([ me.photos.count, ActiveStorage::Blob.count ]).to eq([ 2, 4 ])
  end

  it "takes ten at a time and counts the rest" do
    batch = described_class.new(owner: create(:user), uploads: Array.new(12) { |number| upload("#{number}.jpg") })

    expect(batch.save).to be(false)
    expect([ batch.added.size, batch.left_out, batch.refusals ]).to eq([ 10, 2, [] ])
  end
end
