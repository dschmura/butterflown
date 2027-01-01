require "rails_helper"

RSpec.describe MemoryResource, "as a photo", :photos, type: :model, community_members: true do
  it "starts from fixtures that really do carry a location" do
    expect([ jpeg_with_location, png_with_location, heic_with_location ].map { |bytes| embedded_location?(bytes) }).to eq([ true, true, true ])
  end

  describe "what it carries" do
    it "needs alt text describing what is in it, apart from any caption" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { photo_on(memory, by: author, alt_text: " ") }.to raise_error(ActiveRecord::RecordInvalid)
      expect(photo_on(memory, by: author, body: "Closing night, 1998")).to have_attributes(alt_text: "The cast on stage, bowing", body: "Closing night, 1998")
    end

    it "keeps its alt text, date taken and place encrypted at rest" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author, taken_on: "1998-05-02", place: "Jones Hall")

      raw = MemoryResource.connection.select_one(MemoryResource.sanitize_sql([ "SELECT alt_text, taken_on, place FROM memory_resources WHERE id = ?", photo.id ]))
      expect(raw.values.join).not_to include("bowing", "1998", "Jones")
      expect(photo.reload).to have_attributes(taken_on: "1998-05-02", place: "Jones Hall")
    end

    it "takes alt text and those details only on a photo" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect(build(:memory_resource, memory: memory, contributor: author, alt_text: "x")).not_to be_valid
      expect(build(:memory_resource, memory: memory, contributor: author, place: "Jones Hall")).not_to be_valid
    end

    it "takes when and where on a file too, but not alt text, which is in its own node" do
      author = create(:user)
      file = build(:memory_resource, memory: create(:memory, author: author), contributor: author, kind: "file", body: nil, taken_on: "1998-05", place: "Jones Hall", alt_text: "x")

      file.validate

      expect(file.errors.attribute_names).to include(:alt_text)
      expect(file.errors.attribute_names).not_to include(:taken_on, :place)
    end
  end

  describe "the date taken and the place" do
    it "are kept to whoever added the photo unless they choose to share them, which starts off" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author, taken_on: "1998-05-02", place: "Jones Hall")

      expect(photo.share_details).to be(false)
      expect([ photo.details_shown_to?(author), photo.details_shown_to?(viewer), photo.details_shown_to?(nil) ]).to eq([ true, false, false ])

      photo.update!(share_details: true)

      expect(photo.details_shown_to?(viewer)).to be(true)
    end
  end

  describe "the stored file" do
    it "is cleaned before it is ever stored: no blob written carries its location in the clear" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author)

      # The cleaned photo and the encrypted original: neither carries the location in the clear.
      expect(ActiveStorage::Blob.pluck(:content_type)).to contain_exactly("image/jpeg", "application/octet-stream")
      expect(ActiveStorage::Blob.all.map { |blob| blob.download.include?("GPS") }).to eq([ false, false ])
      expect(embedded_location?(photo.photo.download)).to be(false)
      expect(photo).to be_ready_to_serve
    end

    it "is stored as a JPEG, whatever image it came as, named and labelled so" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author, bytes: png_with_location, filename: "stage.png", content_type: "image/png")

      expect(photo.photo.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("stage.jpg"))
      expect(photo.photo.download.byteslice(0, 2).bytes).to eq([ 0xFF, 0xD8 ])
      expect(embedded_location?(photo.photo.download)).to be(false)
    end

    it "takes an iPhone's HEIC photo, stored as a JPEG without its location" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")

      expect(photo.photo.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("IMG_0042.jpg"))
      expect(photo.photo.download.byteslice(0, 2).bytes).to eq([ 0xFF, 0xD8 ])
      expect(embedded_location?(photo.photo.download)).to be(false)
      # The cleaned photo and the encrypted original: neither carries the location in the clear.
      expect(ActiveStorage::Blob.pluck(:content_type)).to contain_exactly("image/jpeg", "application/octet-stream")
      expect(ActiveStorage::Blob.all.map { |blob| blob.download.include?("GPS") }).to eq([ false, false ])
    end

    it "stores the sample HEIC and HEIF files, labelled image/heic and image/heif, as JPEGs ready to serve" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      fixtures = Rails.root.join("spec/fixtures/files/hotcell")
      photos = [ [ "sample.heic", "image/heic" ], [ "sample.heif", "image/heif" ] ].map do |name, type|
        photo_on(memory, by: author, bytes: fixtures.join(name).binread, filename: name, content_type: type)
      end

      expect(photos.map { |photo| photo.photo.blob.content_type }).to eq(%w[image/jpeg image/jpeg])
      expect(photos).to all(be_ready_to_serve)
    end

    it "takes a HEIC a browser sent as a generic file, or with no label, going by what the file is" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photos = [ "application/octet-stream", "" ].map do |label|
        photo_on(memory, by: author, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: label)
      end

      expect(photos.map { |photo| photo.photo.blob.content_type }).to eq(%w[image/jpeg image/jpeg])
      expect(photos.map { |photo| embedded_location?(photo.photo.download) }).to eq([ false, false ])
    end

    it "takes an image mislabelled as another image type, stored as a JPEG without its location" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author, bytes: png_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")

      expect(photo.photo.blob).to have_attributes(content_type: "image/jpeg", filename: ActiveStorage::Filename.new("IMG_0042.jpg"))
      expect(embedded_location?(photo.photo.download)).to be(false)
    end

    it "takes a generic file that is an image, whatever its name" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author, bytes: jpeg_with_location, filename: "upload", content_type: "application/octet-stream")

      expect(photo.photo.blob.content_type).to eq("image/jpeg")
    end

    it "refuses a generic file that isn't an image, whatever its name" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { photo_on(memory, by: author, bytes: "<html><body>hi</body></html>", filename: "IMG_0042.HEIC", content_type: "application/octet-stream") }
        .to raise_error(ActiveRecord::RecordInvalid, /The photo isn’t a kind of picture/)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "refuses a file labelled as an image that isn't one" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { photo_on(memory, by: author, bytes: "<svg xmlns='http://www.w3.org/2000/svg'/>", filename: "x.png", content_type: "image/png") }
        .to raise_error(ActiveRecord::RecordInvalid, /The photo isn’t a kind of picture/)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "is refused, and nothing stored, when it isn't an image it can clean" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      [ [ "<svg xmlns='http://www.w3.org/2000/svg'/>", "a.svg", "image/svg+xml" ],
        [ "<html><body>not a photo</body></html>", "a.jpg", "image/jpeg" ] ].each do |bytes, filename, content_type|
        expect { photo_on(memory, by: author, bytes: bytes, filename: filename, content_type: content_type) }
          .to raise_error(ActiveRecord::RecordInvalid), filename
      end
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "refuses a real photo labelled as something other than an image, whatever it holds" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      [ [ jpeg_with_location, "a.jpg" ], [ heic_with_location, "IMG_0042.HEIC" ] ].each do |bytes, filename|
        expect { photo_on(memory, by: author, bytes: bytes, filename: filename, content_type: "text/html") }
          .to raise_error(ActiveRecord::RecordInvalid, /The photo couldn’t be cleaned/), filename
      end
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    describe "the pixel limit" do
      def refused(bytes, filename: "photo.png", content_type: "image/png", author:, memory:)
        photo_on(memory, by: author, bytes: bytes, filename: filename, content_type: content_type)
        nil
      rescue ActiveRecord::RecordInvalid => error
        error.record
      end

      def with_the_cell_on(answer, cell:)
        allow(ActiveStorage).to receive(:variant_transformer).and_return(ActiveStorage::HotCell::Client::Transformers::Image::Vips)
        allow(cell).to receive(:perform_in_hotcell) { answer.respond_to?(:call) ? answer.call : answer }
      end

      it "is 100 megapixels" do
        limit = MemoryResource::Photo::Cleaning::MAX_PIXELS

        expect(limit).to eq(100_000_000)
      end

      it "refuses a photo whose header declares more pixels than the limit, before decoding it, with its own message" do
        community = create(:workspace, max_members: 20)
        author = member_in(community)
        memory = create(:memory, workspace: community, author: author, visibility: "community")

        expect(ActiveStorage.variant_transformer).not_to receive(:new)

        record = refused(png_declaring(10_000, 10_001), author:, memory:)

        expect(record.errors.details[:photo]).to eq([ { error: :too_large } ])
        expect(record.errors.full_messages).to include(a_string_including("100 megapixels"))
        expect(ActiveStorage::Blob.count).to eq(0)
      end

      it "reads only the header: a file of a few dozen bytes counts at the size it declares" do
        community = create(:workspace, max_members: 20)
        author = member_in(community)
        memory = create(:memory, workspace: community, author: author, visibility: "community")

        bytes = png_declaring(10_000, 10_001)

        expect(bytes.bytesize).to be < 100
        expect(refused(bytes, author:, memory:).errors.details[:photo]).to eq([ { error: :too_large } ])
      end

      context "with the limit at 256 pixels, so real images are cleaned on either side of it" do
        before { stub_const("MemoryResource::Photo::Cleaning::MAX_PIXELS", 16 * 16) }

        it "cleans and keeps one exactly at the limit" do
          community = create(:workspace, max_members: 20)
          author = member_in(community)
          memory = create(:memory, workspace: community, author: author, visibility: "community")

          expect(refused(jpeg_with_location, filename: "at.jpg", content_type: "image/jpeg", author:, memory:)).to be_nil
          expect(embedded_location?(MemoryResource.last.photo.download)).to be(false)
        end

        it "refuses one a pixel row over it" do
          community = create(:workspace, max_members: 20)
          author = member_in(community)
          memory = create(:memory, workspace: community, author: author, visibility: "community")

          over = Vips::Image.black(16, 17, bands: 3).jpegsave_buffer

          expect(refused(over, filename: "over.jpg", content_type: "image/jpeg", author:, memory:).errors.details[:photo]).to eq([ { error: :too_large } ])
        end
      end

      it "asks the Hot Cell for the header when it is on, which is then the only reader of that file" do
        community = create(:workspace, max_members: 20)
        author = member_in(community)
        memory = create(:memory, workspace: community, author: author, visibility: "community")
        cell = ActiveStorage::HotCell::Client::Operations::Analyzers::Image::Vips

        read_in_the_cell = nil
        with_the_cell_on(-> { { width: 20_000, height: 20_000, pages: 1 } }, cell:)
        allow(cell).to receive(:perform_in_hotcell) do |inputs, *|
          read_in_the_cell = inputs.first.path
          { width: 20_000, height: 20_000, pages: 1 }
        end
        allow(Vips::Image).to receive(:new_from_file).and_call_original

        expect(refused(png_declaring(16, 16), author:, memory:).errors.details[:photo]).to eq([ { error: :too_large } ])
        expect(read_in_the_cell).to be_present
        expect(Vips::Image).not_to have_received(:new_from_file).with(read_in_the_cell, anything)
      end

      {
        "no width" => { height: 16 }, "a nil width" => { width: nil, height: 16 }, "a zero height" => { width: 16, height: 0 },
        "a negative width" => { width: -16, height: 16 }, "a width that isn't a number" => { width: "wide", height: 16 }, "no answer at all" => nil
      }.each do |what, answer|
        it "refuses, as not cleaned, a cell's answer with #{what}" do
          community = create(:workspace, max_members: 20)
          author = member_in(community)
          memory = create(:memory, workspace: community, author: author, visibility: "community")
          cell = ActiveStorage::HotCell::Client::Operations::Analyzers::Image::Vips

          with_the_cell_on(answer, cell:)

          expect(refused(png_declaring(16, 16), author:, memory:).errors.details[:photo]).to eq([ { error: :not_cleaned } ])
          expect(ActiveStorage::Blob.count).to eq(0)
        end
      end

      [ HotCell::PermanentFailure, HotCell::TransientFailure ].each do |failure|
        it "refuses, as not cleaned, when the cell answers #{failure.name.demodulize}" do
          community = create(:workspace, max_members: 20)
          author = member_in(community)
          memory = create(:memory, workspace: community, author: author, visibility: "community")
          cell = ActiveStorage::HotCell::Client::Operations::Analyzers::Image::Vips

          with_the_cell_on(-> { raise failure, "cell" }, cell:)

          expect(refused(png_declaring(16, 16), author:, memory:).errors.details[:photo]).to eq([ { error: :not_cleaned } ])
          expect(ActiveStorage::Blob.count).to eq(0)
        end
      end

      it "refuses, as not cleaned, a header the app reads as zero pixels wide" do
        community = create(:workspace, max_members: 20)
        author = member_in(community)
        memory = create(:memory, workspace: community, author: author, visibility: "community")

        allow(Vips::Image).to receive(:new_from_file).and_wrap_original do |original, path, **options|
          path.include?("upload") ? instance_double(Vips::Image, width: 0, height: 16) : original.call(path, **options)
        end

        expect(refused(png_declaring(16, 16), author:, memory:).errors.details[:photo]).to eq([ { error: :not_cleaned } ])
      end
    end

    describe "the upload's size" do
      it "refuses one over 20 MB by its declared size, before copying, sniffing or measuring it, with the size message" do
        community = create(:workspace, max_members: 20)
        author = member_in(community)
        memory = create(:memory, workspace: community, author: author, visibility: "community")

        big = StringIO.new(jpeg_with_location)
        big.define_singleton_method(:size) { 21.megabytes }
        expect(MemoryResource::Photo::Cleaning).not_to receive(:clean)

        resource = MemoryResource.new(memory: memory, contributor: author, kind: "photo", alt_text: "Too big")
        resource.photo.attach(io: big, filename: "big.jpg", content_type: "image/jpeg")

        expect(resource).not_to be_valid
        expect(resource.errors.details[:photo]).to contain_exactly(a_hash_including(error: :file_size_not_less_than))
        expect(resource.errors.full_messages).to include(a_string_including("20 MB"))
      end
    end

    it "is refused when cleaning leaves any metadata behind" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      allow(MemoryResource::Photo::Cleaning).to receive(:metadata_free?).and_return(false)

      expect { photo_on(memory, by: author) }.to raise_error(ActiveRecord::RecordInvalid, /The photo couldn’t be cleaned/)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "is refused under any image processor but vips, which is what strips it" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      allow(ActiveStorage).to receive(:variant_transformer).and_return(ActiveStorage::Transformers::ImageMagick)

      expect { photo_on(memory, by: author) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "is refused when it comes as a blob already stored, which no cleaning could have touched" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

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

  it "says what is wrong with a date it can't take, and keeps the one it had" do
    author = create(:user)
    photo = photo_on(create(:memory, author: author), by: author, taken_on: "1987")
    wrong = [ { part: "5" }, { year: "87" }, { year: "1987", part: "2", day: "30" } ]

    said = wrong.map { |date| photo.tap { it.moment_attributes = date }.tap(&:valid?).errors.full_messages_for(:taken_on).sole }

    expect(said).to eq([ "When needs a year with the month or season", "When needs four digits, like 1987", "When isn’t a date on the calendar" ])
    expect(photo.taken_on).to eq("1987")
  end
end
