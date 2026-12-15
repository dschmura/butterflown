require "rails_helper"

RSpec.describe StoredFile::Cleaning do
  include StoredFileFixtures

  def small_png(**saver_options)
    image = Vips::Image.xyz(8, 8).extract_band(0).cast(:uchar)
    image.bandjoin([ image, image ]).write_to_buffer(".png", **saver_options)
  end

  def png_chunks(bytes)
    position = 8
    chunks = []
    while position < bytes.bytesize
      length, type = bytes.byteslice(position, 8).unpack("Na4")
      chunks << [ type, bytes.byteslice(position, 12 + length) ]
      position += 12 + length
    end
    chunks
  end

  def png_with_profile(profile)
    chunks = png_chunks(small_png(profile: profile)).select { |type, _| %w[IHDR iCCP IDAT IEND].include?(type) }

    "\x89PNG\r\n\x1A\n".b + chunks.map(&:last).join
  end

  describe ".metadata_free?" do
    it "is false for a JPEG that carries EXIF" do
      expect(described_class.metadata_free?(fixture_bytes("gps.jpg"), "image/jpeg")).to be(false)
    end

    it "is true for a JPEG without APP1 or APP13 segments" do
      bytes = Vips::Image.new_from_buffer(fixture_bytes("gps.jpg"), "").write_to_buffer(".jpg", strip: true)

      expect(described_class.metadata_free?(bytes, "image/jpeg")).to be(true)
    end

    it "is false for bytes that are not a JPEG" do
      expect(described_class.metadata_free?("not an image", "image/jpeg")).to be(false)
    end

    it "is false for a PNG with a text chunk" do
      expect(described_class.metadata_free?(fixture_bytes("alpha.png"), "image/png")).to be(false)
    end

    it "is true for a PNG with no ancillary metadata chunks" do
      expect(described_class.metadata_free?(small_png(strip: true), "image/png")).to be(true)
    end

    it "is true for a PNG whose only profile is sRGB" do
      expect(described_class.metadata_free?(png_with_profile("srgb"), "image/png")).to be(true)
    end

    it "is false for a PNG with another colour profile" do
      expect(described_class.metadata_free?(png_with_profile("cmyk"), "image/png")).to be(false)
    end

    it "is false for a PNG whose profile chunk is empty" do
      empty_profile = "\x89PNG\r\n\x1A\n".b + [ 0 ].pack("N") + "iCCP" + [ Zlib.crc32("iCCP") ].pack("N") + "\0" * 12

      expect(described_class.metadata_free?(empty_profile, "image/png")).to be(false)
    end

    it "is false for a content type it cannot read segments of" do
      expect(described_class.metadata_free?(small_png(strip: true), "image/gif")).to be(false)
    end
  end

  describe ".clean_image" do
    def clean_fixture(name)
      File.open(Rails.root.join("spec/fixtures/files/stored_files", name), "rb") do |file|
        described_class.clean_image(file, filename: name)
      end
    end

    def read_back(cleaned) = Vips::Image.new_from_buffer(cleaned.bytes, "")

    it "strips GPS and camera make from a JPEG" do
      cleaned = clean_fixture("gps.jpg")
      tags = JSON.parse(Open3.capture2("exiftool", "-j", "-n", "-", stdin_data: cleaned.bytes, binmode: true).first).first

      expect(tags.keys & %w[GPSLatitude GPSLongitude Make Model]).to be_empty
      expect(described_class.metadata_free?(cleaned.bytes, "image/jpeg")).to be(true)
    end

    it "turns an orientation-6 photo upright" do
      cleaned = clean_fixture("gps.jpg")

      expect([ cleaned.width, cleaned.height ]).to eq([ 1200, 1600 ])
    end

    it "keeps transparency as PNG and drops text chunks" do
      cleaned = clean_fixture("alpha.png")

      expect([ cleaned.content_type, cleaned.extension ]).to eq([ "image/png", "png" ])
      expect(read_back(cleaned).has_alpha?).to be(true)
      expect(described_class.metadata_free?(cleaned.bytes, "image/png")).to be(true)
    end

    it "outputs a JPEG when there is no alpha" do
      cleaned = clean_fixture("gps.jpg")

      expect([ cleaned.content_type, cleaned.extension ]).to eq([ "image/jpeg", "jpg" ])
    end

    it "keeps the first frame of an animation" do
      cleaned = clean_fixture("two_frames.gif")
      image = read_back(cleaned)
      pages = image.get_typeof("n-pages").positive? ? image.get("n-pages") : 1

      expect(pages).to eq(1)
      expect(cleaned.height).to eq(48)
    end

    it "converts HEIC and AVIF to JPEG" do
      heic = clean_fixture("sample.heic")
      avif = clean_fixture("sample.avif")

      expect([ heic.content_type, avif.content_type ]).to eq([ "image/jpeg", "image/jpeg" ])
      expect([ heic.width, avif.width ]).to eq([ 64, 64 ])
    end

    it "converts to sRGB" do
      cmyk = Vips::Image.xyz(16, 16).extract_band(0).cast(:uchar).bandjoin_const([ 0, 0, 0 ]).copy(interpretation: :cmyk)
      cleaned = described_class.clean_image(StringIO.new(cmyk.write_to_buffer(".jpg")), filename: "cmyk.jpg")

      expect(read_back(cleaned).interpretation).to eq(:srgb)
      expect(read_back(cleaned).bands).to eq(3)
    end

    it "caps the longest side at 4096" do
      wide = Vips::Image.xyz(5000, 40).extract_band(0).cast(:uchar).write_to_buffer(".png")
      cleaned = described_class.clean_image(StringIO.new(wide), filename: "wide.png")

      expect([ cleaned.width, cleaned.height ]).to eq([ 4096, 33 ])
    end

    it "refuses bytes that are not an allowed image, whatever their name" do
      pdf = StringIO.new("%PDF-1.7\n1 0 obj\n<< >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n")

      expect { described_class.clean_image(pdf, filename: "holiday.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_allowed)
      }
    end

    it "refuses unrecognisable bytes even when the name says image" do
      noise = StringIO.new(Random.new(1).bytes(64))

      expect { described_class.clean_image(noise, filename: "photo.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_allowed)
      }
    end

    it "refuses an allowed type whose bytes will not decode" do
      truncated = StringIO.new(fixture_bytes("gps.jpg").byteslice(0, 40))

      expect { described_class.clean_image(truncated, filename: "broken.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_cleaned)
      }
    end

    it "refuses over 100 MP from the header before decoding" do
      allow(ActiveStorage.variant_transformer).to receive(:new).and_call_original

      expect { clean_fixture("big_header.png") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:too_many_pixels)
      }
      expect(ActiveStorage.variant_transformer).not_to have_received(:new)
    end

    def with_cell_header(answer)
      cell = Class.new { def self.name = "ActiveStorage::HotCell::Client::Transformers::Image::Vips" }
      allow(ActiveStorage).to receive(:variant_transformer).and_return(cell)
      allow(StoredFiles::HotCell::Images::Header).to receive(:perform_in_hotcell).and_return(answer)
    end

    it "refuses when the cell's header read gives no size" do
      with_cell_header({})

      expect { clean_fixture("gps.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_cleaned)
      }
      expect(StoredFiles::HotCell::Images::Header).to have_received(:perform_in_hotcell)
    end

    it "refuses when the cell's header read does not say whether there is alpha" do
      with_cell_header({ width: 16, height: 16 })

      expect { clean_fixture("gps.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_cleaned)
      }
    end

    it "refuses rather than store raw under a transformer that cannot strip" do
      allow(ActiveStorage).to receive(:variant_transformer).and_return(Class.new)

      expect { clean_fixture("gps.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_cleaned)
      }
    end

    it "refuses output that still carries metadata" do
      leaky = Class.new do
        def self.name = "ActiveStorage::Transformers::Vips"
        def self.new(*) = Object.new.tap { |transformer| transformer.define_singleton_method(:transform) { |_file, **, &block| File.open(Rails.root.join("spec/fixtures/files/stored_files/gps.jpg"), "rb", &block) } }
      end
      allow(ActiveStorage).to receive(:variant_transformer).and_return(leaky)

      expect { clean_fixture("gps.jpg") }.to raise_error(described_class::Refused) { |error|
        expect(error.reason).to eq(:not_cleaned)
      }
    end
  end
end
