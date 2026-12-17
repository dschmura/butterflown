require "rails_helper"

RSpec.describe StoredFile::AnimationCleaning do
  include StoredFileFixtures

  def with_source(bytes)
    Tempfile.create("animation", binmode: true) do |source|
      source.write(bytes)
      source.flush
      yield source
    end
  end

  def clean(bytes, pixels: StoredFiles.config.image.pixels, longest_side: 1280)
    with_source(bytes) { |source| described_class.clean(source, pixels:, longest_side:) }
  end

  def frames_of(bytes) = Vips::Image.new_from_buffer(bytes, "", n: -1)

  def gif_with_comment(comment)
    extension = "!\xFE".b + [ comment.bytesize ].pack("C") + comment + "\0"
    fixture_bytes("two_frames.gif").byteslice(0..-2) + extension + ";"
  end

  def gif_timed(*delays)
    frames_of(fixture_bytes("two_frames.gif")).mutate { |image| image.set_type!(Vips::ARRAY_INT_TYPE, "delay", delays) }.write_to_buffer(".gif")
  end

  def webp_with_xmp(xmp)
    frames_of(fixture_bytes("two_frames.gif")).mutate { |image| image.set_type!(Vips::BLOB_TYPE, "xmp-data", xmp) }.write_to_buffer(".webp")
  end

  def refusal_of
    yield
    nil
  rescue StoredFile::Cleaning::Refused => refused
    refused.reason
  end

  describe ".frames_in" do
    it "counts an animation's frames" do
      count = with_source(fixture_bytes("two_frames.gif")) { described_class.frames_in(it) }

      expect(count).to eq(2)
    end

    it "is one for a still, and for a type whose pages are not frames" do
      counts = %w[gps.jpg sample.heic].map { |name| with_source(fixture_bytes(name)) { described_class.frames_in(it) } }

      expect(counts).to eq([ 1, 1 ])
    end

    it "is one when an older cell's header names no pages" do
      cell = Class.new { def self.name = "ActiveStorage::HotCell::Client::Transformers::Image::Vips" }
      allow(ActiveStorage).to receive(:variant_transformer).and_return(cell)
      allow(StoredFiles::HotCell::Images::Header).to receive(:perform_in_hotcell).and_return({ width: 64, height: 48, has_alpha: true })

      count = with_source(fixture_bytes("two_frames.gif")) { described_class.frames_in(it) }

      expect(count).to eq(1)
    end
  end

  describe ".clean" do
    it "keeps every frame, its timing and its size, as a WebP" do
      original = frames_of(fixture_bytes("two_frames.gif"))

      cleaned = clean(gif_timed(300, 700))

      moving = frames_of(cleaned.bytes)
      expect(cleaned.content_type).to eq("image/webp")
      expect([ cleaned.width, cleaned.height ]).to eq([ original.width, original.get("page-height") ])
      expect([ moving.get("n-pages"), moving.get("delay") ]).to eq([ 2, [ 300, 700 ] ])
    end

    it "drops a GIF's comment" do
      bytes = gif_with_comment("taken at home")

      cleaned = clean(bytes)

      expect(bytes).to include("taken at home")
      expect(cleaned.bytes).not_to include("taken at home")
    end

    it "drops a WebP's XMP" do
      bytes = webp_with_xmp("<x:xmpmeta>taken at home</x:xmpmeta>")

      cleaned = clean(bytes)

      expect(bytes).to include("taken at home")
      expect(cleaned.bytes).not_to include("taken at home")
    end

    it "fits each frame, not the strip of them, within the longest side" do
      cleaned = clean(fixture_bytes("two_frames.gif"), longest_side: 32)

      expect([ cleaned.width, cleaned.height ].max).to eq(32)
      expect(frames_of(cleaned.bytes).get("n-pages")).to eq(2)
    end

    it "counts every frame towards the pixel cap" do
      one_frame = Vips::Image.new_from_buffer(fixture_bytes("two_frames.gif"), "").then { it.width * it.height }

      expect(refusal_of { clean(fixture_bytes("two_frames.gif"), pixels: one_frame) }).to eq(:too_many_pixels)
      expect(refusal_of { clean(fixture_bytes("two_frames.gif"), pixels: one_frame * 2) }).to be_nil
    end
  end

  describe ".clean, on an animation of many small frames" do
    it "refuses more frames than the cap, whatever their size" do
      stub_const("#{described_class}::FRAMES", 1)

      expect(refusal_of { clean(fixture_bytes("two_frames.gif")) }).to eq(:too_many_frames)
    end
  end

  describe ".frames_alone?" do
    it "is false for a WebP that still carries metadata, a still, and bytes that are not a WebP" do
      still = Vips::Image.new_from_buffer(fixture_bytes("two_frames.gif"), "").write_to_buffer(".webp", strip: true)

      expect(described_class.frames_alone?(webp_with_xmp("<x:xmpmeta/>"))).to be(false)
      expect(described_class.frames_alone?(still)).to be(false)
      expect(described_class.frames_alone?(fixture_bytes("two_frames.gif"))).to be(false)
    end
  end
end
