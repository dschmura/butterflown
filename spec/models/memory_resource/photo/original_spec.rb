require "rails_helper"

RSpec.describe MemoryResource::Photo::Original, :photos, type: :model, community_members: true do
  include PhotoHelpers

  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  def stored_bytes(attachment) = attachment.blob.service.download(attachment.blob.key)

  def plaintext_in?(bytes)
    bytes.start_with?("\xFF\xD8".b) || bytes.byteslice(4, 4) == "ftyp" || bytes.start_with?("\x89PNG".b) ||
      bytes.include?("Exif") || bytes.include?("GPS")
  end

  describe "keeping it" do
    it "keeps the exact upload, encrypted, beside the cleaned photo" do
      photo = photo_on(memory, by: author)

      expect(photo.photo_original).to be_attached
      expect(photo.photo_original.blob).to have_attributes(content_type: "application/octet-stream", filename: ActiveStorage::Filename.new("original"))
      expect(plaintext_in?(stored_bytes(photo.photo_original))).to be(false)
      expect(photo.original_bytes).to eq(jpeg_with_location)
      expect(photo.original_content_type).to eq("image/jpeg")
    end

    it "keeps an iPhone's HEIC as it came, metadata and all, never as plaintext" do
      photo = photo_on(memory, by: author, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")

      expect(photo.original_bytes).to eq(heic_with_location)
      expect(embedded_location?(photo.original_bytes)).to be(true)
      expect(plaintext_in?(stored_bytes(photo.photo_original))).to be(false)
      expect(photo.original_content_type).to eq("image/heic")
    end

    it "never hands the plaintext to storage, even for a moment" do
      uploaded = []
      service = ActiveStorage::Blob.service
      allow(service).to receive(:upload).and_wrap_original do |original, key, io, **options|
        uploaded << io.read.tap { io.rewind }
        original.call(key, io, **options)
      end

      photo_on(memory, by: author)

      expect(uploaded.size).to eq(2)
      expect(uploaded).not_to include(jpeg_with_location)
      expect(uploaded.map { |bytes| bytes.include?("GPS") || bytes.include?("Exif") }).to eq([ false, false ])
    end

    it "takes no original attached any other way, so nothing can store one in the clear" do
      photo = photo_on(memory, by: author)
      photo.photo_original.attach(io: StringIO.new(jpeg_with_location), filename: "original", content_type: "application/octet-stream")

      expect(photo).not_to be_valid
      expect(photo.errors.details[:photo_original]).to include(error: :not_allowed)
    end

    it "encrypts each the same way twice into different bytes" do
      first, second = 2.times.map { photo_on(memory, by: author) }

      expect(stored_bytes(first.photo_original)).not_to eq(stored_bytes(second.photo_original))
      expect([ first.original_bytes, second.original_bytes ]).to all(eq(jpeg_with_location))
    end

    it "keeps nothing of an upload it refuses: one it can't clean, one too large, one over 20 MB" do
      refusals = [
        -> { photo_on(memory, by: author, bytes: "<html></html>", filename: "a.jpg", content_type: "image/jpeg") },
        -> { photo_on(memory, by: author, bytes: png_declaring(10_000, 10_001), filename: "huge.png", content_type: "image/png") }
      ]
      refusals.each { |upload| expect(&upload).to raise_error(ActiveRecord::RecordInvalid) }

      big = StringIO.new(jpeg_with_location)
      big.define_singleton_method(:size) { 21.megabytes }
      resource = MemoryResource.new(memory: memory, contributor: author, kind: "photo", alt_text: "Big")
      resource.photo.attach(io: big, filename: "big.jpg", content_type: "image/jpeg")
      expect(resource.save).to be(false)

      expect(ActiveStorage::Blob.count).to eq(0)
    end
  end

  describe "reading it back" do
    it "refuses a ciphertext that was changed, rather than return anything" do
      photo = photo_on(memory, by: author)
      blob = photo.photo_original.blob
      tampered = stored_bytes(photo.photo_original).dup
      tampered.setbyte(tampered.bytesize - 1, tampered.getbyte(tampered.bytesize - 1) ^ 0x01)
      blob.service.upload(blob.key, StringIO.new(tampered))

      expect { photo.reload.original_bytes }.to raise_error(described_class::Unreadable)
    end

    it "refuses one cut short" do
      photo = photo_on(memory, by: author)
      blob = photo.photo_original.blob
      blob.service.upload(blob.key, StringIO.new(stored_bytes(photo.photo_original).byteslice(0, 10)))

      expect { photo.reload.original_bytes }.to raise_error(described_class::Unreadable)
    end

    it "derives its key from the app's encryption key, apart from what Active Record encrypts with it" do
      key = described_class.key

      expect(key.bytesize).to eq(32)
      expect(key).not_to eq(ActiveRecord::Encryption.key_generator.derive_key_from(ActiveRecord::Encryption.config.primary_key))
    end
  end

  describe "letting it go" do
    def gone?(attachment)
      blob = attachment.blob
      !ActiveStorage::Blob.exists?(blob.id) && !blob.service.exist?(blob.key)
    end

    it "goes with the photo" do
      photo = photo_on(memory, by: author)
      original = photo.photo_original

      perform_enqueued_jobs { photo.destroy! }

      expect(gone?(original)).to be(true)
    end

    it "goes with the 90-day purge of a deleted memory" do
      original = photo_on(memory, by: author).photo_original
      travel_to(91.days.ago) { memory.discard! }

      perform_enqueued_jobs { Memory.purge_deleted }

      expect(gone?(original)).to be(true)
    end

    it "goes with the purge of a private memory its author left behind" do
      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")
      original = photo_on(private_memory, by: author).photo_original
      community.memberships.find_by!(user: author).leave!

      perform_enqueued_jobs { Memory.purge_left_behind(now: 91.days.from_now) }

      expect(gone?(original)).to be(true)
    end

    it "goes when its contributor's account is deleted, while the cleaned photo stays, credited" do
      contributor = community_member
      photo = photo_on(memory, by: contributor)
      original = photo.photo_original

      contributor.request_deletion!
      perform_enqueued_jobs { contributor.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute) }

      expect(gone?(original)).to be(true)
      expect(photo.reload.photo).to be_attached
      expect(photo.photo_original).not_to be_attached
    end
  end

  describe "keeping a reflection as one's own memory" do
    it "copies the writer's originals as new encrypted attachments, cleaned again from the original" do
      writer = community_member
      reflection = memory.add_reflection(by: writer, body: "I was there")
      theirs = photo_on(memory, by: writer, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")
      memory.discard!

      copy = reflection.keep_as_memory!.resources.find(&:kind_photo?)

      expect(copy.original_bytes).to eq(heic_with_location)
      expect(copy.original_content_type).to eq("image/heic")
      expect(copy.photo_original.blob).not_to eq(theirs.photo_original.blob)
      expect(stored_bytes(copy.photo_original)).not_to eq(stored_bytes(theirs.photo_original))
      expect(embedded_location?(copy.photo.download)).to be(false)
    end
  end
end
