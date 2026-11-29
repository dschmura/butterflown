require "rails_helper"

RSpec.describe MemoryResource, "as a photo", :photos, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  it "starts from fixtures that really do carry a location" do
    expect([ jpeg_with_location, png_with_location, heic_with_location ].map { |bytes| embedded_location?(bytes) }).to eq([ true, true, true ])
  end

  describe "what it carries" do
    it "needs alt text describing what is in it, apart from any caption" do
      expect { photo_on(memory, by: author, alt_text: " ") }.to raise_error(ActiveRecord::RecordInvalid)
      expect(photo_on(memory, by: author, body: "Closing night, 1998")).to have_attributes(alt_text: "The cast on stage, bowing", body: "Closing night, 1998")
    end

    it "keeps its alt text, date taken and place encrypted at rest" do
      photo = photo_on(memory, by: author, taken_on: "1998-05-02", place: "Jones Hall")

      raw = MemoryResource.connection.select_one(MemoryResource.sanitize_sql([ "SELECT alt_text, taken_on, place FROM memory_resources WHERE id = ?", photo.id ]))
      expect(raw.values.join).not_to include("bowing", "1998", "Jones")
      expect(photo.reload).to have_attributes(taken_on: "1998-05-02", place: "Jones Hall")
    end

    it "takes alt text and those details only on a photo" do
      expect(build(:memory_resource, memory: memory, contributor: author, alt_text: "x")).not_to be_valid
      expect(build(:memory_resource, memory: memory, contributor: author, place: "Jones Hall")).not_to be_valid
    end
  end

  describe "the date taken and the place" do
    let(:photo) { photo_on(memory, by: author, taken_on: "1998-05-02", place: "Jones Hall") }

    it "are kept to whoever added the photo unless they choose to share them, which starts off" do
      expect(photo.share_details).to be(false)
      expect([ photo.details_shown_to?(author), photo.details_shown_to?(viewer), photo.details_shown_to?(nil) ]).to eq([ true, false, false ])

      photo.update!(share_details: true)

      expect(photo.details_shown_to?(viewer)).to be(true)
    end
  end

  describe "the stored file" do
    it "is cleaned before it is ever stored: the only blob written carries no location" do
      photo = photo_on(memory, by: author)

      expect(ActiveStorage::Blob.count).to eq(1)
      expect(embedded_location?(photo.photo.download)).to be(false)
      expect(photo).to be_ready_to_serve
    end

    it "is stored as a JPEG, whatever image it came as, named and labelled so" do
      photo = photo_on(memory, by: author, bytes: png_with_location, filename: "stage.png", content_type: "image/png")

      expect(photo.photo.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("stage.jpg"))
      expect(photo.photo.download.byteslice(0, 2).bytes).to eq([ 0xFF, 0xD8 ])
      expect(embedded_location?(photo.photo.download)).to be(false)
    end

    it "takes an iPhone's HEIC photo, stored as a JPEG without its location" do
      photo = photo_on(memory, by: author, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")

      expect(photo.photo.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("IMG_0042.jpg"))
      expect(photo.photo.download.byteslice(0, 2).bytes).to eq([ 0xFF, 0xD8 ])
      expect(embedded_location?(photo.photo.download)).to be(false)
      expect(ActiveStorage::Blob.count).to eq(1)
    end

    it "stores the sample HEIC and HEIF files, labelled image/heic and image/heif, as JPEGs ready to serve" do
      fixtures = Rails.root.join("spec/fixtures/files/hotcell")
      photos = [ [ "sample.heic", "image/heic" ], [ "sample.heif", "image/heif" ] ].map do |name, type|
        photo_on(memory, by: author, bytes: fixtures.join(name).binread, filename: name, content_type: type)
      end

      expect(photos.map { |photo| photo.photo.blob.content_type }).to eq(%w[image/jpeg image/jpeg])
      expect(photos).to all(be_ready_to_serve)
    end

    it "takes a HEIC a browser sent as a generic file, or with no label, going by what the file is" do
      photos = [ "application/octet-stream", "" ].map do |label|
        photo_on(memory, by: author, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: label)
      end

      expect(photos.map { |photo| photo.photo.blob.content_type }).to eq(%w[image/jpeg image/jpeg])
      expect(photos.map { |photo| embedded_location?(photo.photo.download) }).to eq([ false, false ])
    end

    it "takes an image mislabelled as another image type, stored as a JPEG without its location" do
      photo = photo_on(memory, by: author, bytes: png_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")

      expect(photo.photo.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("IMG_0042.jpg"))
      expect(embedded_location?(photo.photo.download)).to be(false)
    end

    it "takes a generic file that is an image, whatever its name" do
      photo = photo_on(memory, by: author, bytes: jpeg_with_location, filename: "upload", content_type: "application/octet-stream")

      expect(photo.photo.blob.content_type).to eq("image/jpeg")
    end

    it "refuses a generic file that isn't an image, whatever its name" do
      expect { photo_on(memory, by: author, bytes: "<html><body>hi</body></html>", filename: "IMG_0042.HEIC", content_type: "application/octet-stream") }
        .to raise_error(ActiveRecord::RecordInvalid, /Photo/)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "refuses a file labelled as an image that isn't one" do
      expect { photo_on(memory, by: author, bytes: "<svg xmlns='http://www.w3.org/2000/svg'/>", filename: "x.png", content_type: "image/png") }
        .to raise_error(ActiveRecord::RecordInvalid, /Photo/)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "is refused, and nothing stored, when it isn't an image it can clean" do
      [ [ "<svg xmlns='http://www.w3.org/2000/svg'/>", "a.svg", "image/svg+xml" ],
        [ "<html><body>not a photo</body></html>", "a.jpg", "image/jpeg" ] ].each do |bytes, filename, content_type|
        expect { photo_on(memory, by: author, bytes: bytes, filename: filename, content_type: content_type) }
          .to raise_error(ActiveRecord::RecordInvalid), filename
      end
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "refuses a real photo labelled as something other than an image, whatever it holds" do
      [ [ jpeg_with_location, "a.jpg" ], [ heic_with_location, "IMG_0042.HEIC" ] ].each do |bytes, filename|
        expect { photo_on(memory, by: author, bytes: bytes, filename: filename, content_type: "text/html") }
          .to raise_error(ActiveRecord::RecordInvalid, /couldn't be cleaned/i), filename
      end
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    describe "the pixel limit" do
      let(:limit) { MemoryResource::Photo::Cleaning::MAX_PIXELS }

      def refusal_for(width, height)
        photo_on(memory, by: author, bytes: png_declaring(width, height), filename: "huge.png", content_type: "image/png")
        nil
      rescue ActiveRecord::RecordInvalid => error
        error.record.errors.details[:photo]
      end

      it "is 100 megapixels" do
        expect(limit).to eq(100_000_000)
      end

      it "refuses a photo whose header declares more pixels than the limit, before decoding it, with its own message" do
        expect(Vips::Image).not_to receive(:thumbnail)
        expect(ActiveStorage.variant_transformer).not_to receive(:new)

        expect(refusal_for(10_000, 10_001)).to eq([ { error: :too_large } ])
        expect(ActiveStorage::Blob.count).to eq(0)
        expect(I18n.t("activerecord.errors.models.memory_resource.attributes.photo.too_large")).to include("100 megapixels")
      end

      it "takes one exactly at the limit, on to cleaning" do
        # Its 100 MP decode stood in for by a small clean JPEG, which the check that follows reads like any.
        small = Vips::Image.black(4, 4, bands: 3).jpegsave_buffer(strip: true)
        stand_in = Class.new { define_method(:transform) { |*, **, &block| block.call(StringIO.new(small)) } }.new
        allow(ActiveStorage.variant_transformer).to receive(:new).and_return(stand_in)

        expect(refusal_for(10_000, 10_000)).to be_nil
        expect(MemoryResource.last.photo.blob.content_type).to eq("image/jpeg")
      end

      it "reads only the header: the declared size counts, not the bytes" do
        expect(png_declaring(10_000, 10_001).bytesize).to be < 100
        expect(MemoryResource::Photo::Cleaning.pixels_in(StringIO.new(png_declaring(10_000, 10_001)), filename: "huge.png")).to eq(100_010_000)
      end

      it "asks the Hot Cell for the header when it is on, and never reads it in the app" do
        cell = ActiveStorage::HotCell::Client::Operations::Analyzers::Image::Vips
        allow(ActiveStorage).to receive(:variant_transformer).and_return(ActiveStorage::HotCell::Client::Transformers::Image::Vips)
        allow(cell).to receive(:perform_in_hotcell).and_return({ width: 20_000, height: 20_000, pages: 1 })
        # Active Storage's own analyzer, which the app's config sends to the cell too when it is on, isn't this.
        allow(Vips::Image).to receive(:new_from_file).and_call_original
        expect(Vips::Image).not_to receive(:new_from_file).with(a_string_matching(%r{/upload}), anything)

        expect(refusal_for(16, 16)).to eq([ { error: :too_large } ])
        expect(cell).to have_received(:perform_in_hotcell).with([ an_instance_of(File) ], [], {})
      end
    end

    it "is refused when cleaning leaves any metadata behind" do
      allow(MemoryResource::Photo::Cleaning).to receive(:metadata_free?).and_return(false)

      expect { photo_on(memory, by: author) }.to raise_error(ActiveRecord::RecordInvalid, /couldn't be cleaned/i)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "is refused under any image processor but vips, which is what strips it" do
      allow(ActiveStorage).to receive(:variant_transformer).and_return(ActiveStorage::Transformers::ImageMagick)

      expect { photo_on(memory, by: author) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "is refused when it comes as a blob already stored, which no cleaning could have touched" do
      stored = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(jpeg_with_location), filename: "raw.jpg", content_type: "image/jpeg")
      resource = MemoryResource.new(memory: memory, contributor: author, kind: "photo", alt_text: "x")
      resource.photo.attach(stored.signed_id)

      expect(resource).not_to be_valid
    end
  end

  describe MemoryResource::Photo::Cleaning, ".metadata_free?" do
    def jpeg_with(*segments) = "\xFF\xD8".b + segments.join.b + "\xFF\xDA\x00\x02".b

    def segment(marker, payload) = [ 0xFF, marker ].pack("C*") + [ payload.bytesize + 2 ].pack("n") + payload.b

    it "passes a JPEG carrying only its image segments" do
      expect(described_class.metadata_free?(jpeg_with(segment(0xE0, "JFIF\x00")))).to be(true)
    end

    it "refuses EXIF or XMP (APP1) and IPTC (APP13) left in it" do
      expect(described_class.metadata_free?(jpeg_with(segment(0xE1, "Exif\x00\x00GPS")))).to be(false)
      expect(described_class.metadata_free?(jpeg_with(segment(0xED, "Photoshop 3.0")))).to be(false)
    end

    it "refuses anything that isn't a JPEG, or one cut off before its image" do
      expect(described_class.metadata_free?(png_with_location)).to be(false)
      expect(described_class.metadata_free?("\xFF\xD8".b + segment(0xE0, "JFIF"))).to be(false)
      expect(described_class.metadata_free?(nil)).to be(false)
    end
  end
end
