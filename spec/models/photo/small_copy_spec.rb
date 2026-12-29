require "rails_helper"

RSpec.describe Photo::SmallCopy, :photos, type: :model do
  include ActiveJob::TestHelper

  def photo_sized(width, height)
    photo = Photo.new(owner: create(:user))
    photo.image.attach(io: StringIO.new(Vips::Image.black(width, height, bands: 3).jpegsave_buffer), filename: "stage.jpg", content_type: "image/jpeg")
    photo.tap(&:save!)
  end

  def size_of(bytes) = Vips::Image.new_from_buffer(bytes, "").size

  it "fits a large photo within its longest side, whole and in proportion" do
    photo = photo_sized(3000, 1500)

    copy = described_class.new(photo.image).download

    expect(size_of(copy)).to eq([ 1200, 600 ])
    expect(size_of(photo.image.download)).to eq([ 3000, 1500 ])
  end

  it "never enlarges a photo already smaller than that" do
    copy = described_class.new(photo_sized(40, 30).image).download

    expect(size_of(copy)).to eq([ 40, 30 ])
  end

  it "is made once, then kept" do
    photo = photo_sized(3000, 1500)
    described_class.new(photo.image).download

    expect { described_class.new(Photo.find(photo.id).image).download }.not_to change(ActiveStorage::Blob, :count)
  end

  it "gives the whole photo when no copy can be made" do
    photo = photo_sized(3000, 1500)
    allow(ActiveStorage.variant_transformer).to receive(:new).and_raise(Vips::Error, "no")

    expect(described_class.new(photo.image).download).to eq(photo.image.download)
  end

  it "gives the whole photo when the copy's file is missing" do
    photo = photo_sized(3000, 1500)
    described_class.new(photo.image).download
    copy = photo.image.blob.variant_records.sole.image.blob
    copy.service.delete(copy.key)

    expect(described_class.new(Photo.find(photo.id).image).download).to eq(photo.image.download)
  end

  it "goes when its photo is deleted" do
    photo = photo_sized(3000, 1500)
    described_class.new(photo.image).download
    copy = photo.image.blob.variant_records.sole.image.blob
    expect(stored?(copy)).to eq([ true ])

    perform_enqueued_jobs { photo.delete_for_good }

    expect(stored?(copy)).to eq([ false ])
  end
end
