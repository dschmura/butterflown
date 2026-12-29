require "rails_helper"

RSpec.describe Photo, :photos, type: :model do
  include PhotoHelpers

  def photo_of(owner, bytes: jpeg_with_location, filename: "stage.jpg", content_type: "image/jpeg", **attrs)
    Photo.new(owner: owner, **attrs).tap { |photo| photo.image.attach(io: StringIO.new(bytes), filename: filename, content_type: content_type) }
  end

  it "belongs to a person, and needs no memory, community or description" do
    owner = create(:user)

    photo = photo_of(owner).tap(&:save!)

    expect(owner.photos).to eq([ photo ])
    expect(photo).to be_ready_to_serve
  end

  it "needs an image and an owner" do
    photo = Photo.new

    expect(photo).not_to be_valid
    expect(photo.errors.attribute_names).to include(:image, :owner)
  end

  it "stores the image without its location" do
    photo = photo_of(create(:user), bytes: png_with_location, filename: "stage.png", content_type: "image/png").tap(&:save!)

    expect(photo.image.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("stage.jpg"))
    expect(embedded_location?(photo.image.download)).to be(false)
  end

  it "keeps the exact upload encrypted, opening for its owner and nobody else" do
    photo = photo_of(create(:user)).tap(&:save!)

    expect(photo.image_original.download).not_to include("GPS", "Exif")
    expect(photo.original_bytes).to eq(jpeg_with_location)
    expect(photo.original_content_type).to eq("image/jpeg")

    photo.update_columns(owner_id: create(:user).id)
    expect { photo.reload.original_bytes }.to raise_error(MemoryResource::Photo::Original::Unreadable)
  end

  it "refuses what can't be cleaned, storing nothing, and says so plainly" do
    photo = photo_of(create(:user), bytes: "<svg/>", filename: "stage.jpg")

    expect { photo.save }.not_to change(ActiveStorage::Blob, :count)
    expect(photo.errors[:image]).to include(I18n.t("activerecord.errors.models.photo.attributes.image.not_cleaned"))
  end

  it "takes an original from cleaning alone" do
    photo = photo_of(create(:user)).tap(&:save!)

    photo.image_original.attach(io: StringIO.new(jpeg_with_location), filename: "raw.jpg", content_type: "image/jpeg")

    expect(photo.errors).to be_of_kind(:image_original, :not_allowed)
  end

  it "keeps its description, date and place encrypted at rest" do
    photo = photo_of(create(:user), description: "The cast, bowing", taken_on: "1998-05-02", place: "Jones Hall").tap(&:save!)

    raw = Photo.connection.select_one(Photo.sanitize_sql([ "SELECT description, taken_on, place FROM photos WHERE id = ?", photo.id ]))

    expect(raw.values.join).not_to include("bowing", "1998", "Jones")
    expect(photo.reload).to have_attributes(description: "The cast, bowing", taken_on: "1998-05-02", place: "Jones Hall")
  end

  it "takes both files with it when it goes" do
    photo = photo_of(create(:user)).tap(&:save!)
    blobs = [ photo.image.blob, photo.image_original.blob ]

    perform_enqueued_jobs { photo.destroy! }

    expect(ActiveStorage::Blob.where(id: blobs.map(&:id))).to be_empty
    expect(blobs.map { |blob| blob.service.exist?(blob.key) }).to eq([ false, false ])
  end
end
