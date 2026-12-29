require "rails_helper"

RSpec.describe MemoryResource::Photo::Original, :photos, type: :model, community_members: true do
  include PhotoHelpers

  def stored_bytes(attachment) = attachment.blob.service.download(attachment.blob.key)

  def plaintext_in?(bytes)
    bytes.start_with?("\xFF\xD8".b) || bytes.byteslice(4, 4) == "ftyp" || bytes.start_with?("\x89PNG".b) ||
      bytes.include?("Exif") || bytes.include?("GPS")
  end

  def gone?(attachment)
    blob = attachment.blob
    !ActiveStorage::Blob.exists?(blob.id) && !blob.service.exist?(blob.key)
  end

  def with_primary_keys(*keys)
    config = ActiveRecord::Encryption.config
    original = config.primary_key
    config.primary_key = keys.one? ? keys.first : keys
    yield
  ensure
    config.primary_key = original
  end

  describe "keeping it" do
    # The proof: every byte handed to storage, as it went.
    it "never hands the plaintext to storage, even for a moment" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      uploaded = []
      allow(ActiveStorage::Blob.service).to receive(:upload).and_wrap_original do |original, key, io, **options|
        uploaded << io.read.tap { io.rewind }
        original.call(key, io, **options)
      end

      photo_on(memory, by: author)

      expect(uploaded.size).to eq(2)
      expect(uploaded).not_to include(jpeg_with_location)
      expect(uploaded.map { |bytes| bytes.include?("GPS") || bytes.include?("Exif") }).to eq([ false, false ])
    end

    it "keeps the exact upload, encrypted, beside the cleaned photo" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author)

      expect(photo.photo_original.blob).to have_attributes(content_type: "application/octet-stream", filename: ActiveStorage::Filename.new("original"))
      expect(plaintext_in?(stored_bytes(photo.photo_original))).to be(false)
      expect(photo.original_bytes).to eq(jpeg_with_location)
      expect(photo.original_content_type).to eq("image/jpeg")
    end

    it "keeps it whatever its random first bytes happen to look like" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      gzip_lookalike = "\x1F\x8B\x08".b + SecureRandom.random_bytes(described_class::NONCE_BYTES - 3)
      allow_any_instance_of(OpenSSL::Cipher).to receive(:random_iv) { |cipher| cipher.iv = gzip_lookalike } # rubocop:disable RSpec/AnyInstance

      photo = photo_on(memory, by: author)

      expect(photo.photo_original.blob.content_type).to eq("application/octet-stream")
      expect(photo.original_bytes).to eq(jpeg_with_location)
    end

    it "keeps an iPhone's HEIC as it came, metadata and all" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")

      expect(photo.original_bytes).to eq(heic_with_location)
      expect(embedded_location?(photo.original_bytes)).to be(true)
      expect(plaintext_in?(stored_bytes(photo.photo_original))).to be(false)
      expect(photo.original_content_type).to eq("image/heic")
    end

    it "records which key encrypted it, by fingerprint, never the key" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author)

      expect(photo.original_key_fingerprint).to eq(described_class.fingerprint(described_class.key))
      expect(photo.original_key_fingerprint).to match(/\A\h{16}\z/)
      expect(described_class.key.unpack1("H*")).not_to include(photo.original_key_fingerprint * 2)
    end

    it "takes no original attached any other way, so nothing can store one in the clear" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author)
      photo.photo_original.attach(io: StringIO.new(jpeg_with_location), filename: "original", content_type: "application/octet-stream")

      expect(photo).not_to be_valid
      expect(photo.errors.details[:photo_original]).to include(error: :not_allowed)
    end

    it "encrypts the same photo twice into different bytes" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      first, second = 2.times.map { photo_on(memory, by: author) }

      expect(stored_bytes(first.photo_original)).not_to eq(stored_bytes(second.photo_original))
      expect([ first.original_bytes, second.original_bytes ]).to all(eq(jpeg_with_location))
    end
  end

  describe "an upload it refuses keeps nothing" do
    it "keeps nothing of one it can't clean" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { photo_on(memory, by: author, bytes: "<html></html>", filename: "a.jpg", content_type: "image/jpeg") }.to raise_error(ActiveRecord::RecordInvalid)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "keeps nothing of one over 100 megapixels" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { photo_on(memory, by: author, bytes: png_declaring(10_000, 10_001), filename: "huge.png", content_type: "image/png") }.to raise_error(ActiveRecord::RecordInvalid)
      expect(ActiveStorage::Blob.count).to eq(0)
    end

    it "keeps nothing of one over 20 MB, refused by the size validation itself" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      big = StringIO.new(jpeg_with_location)
      big.define_singleton_method(:size) { 21.megabytes }
      resource = MemoryResource.new(memory: memory, contributor: author, kind: "photo", alt_text: "Big")
      resource.photo.attach(io: big, filename: "big.jpg", content_type: "image/jpeg")

      expect(resource.save).to be(false)
      expect(resource.errors.details[:photo]).to contain_exactly(a_hash_including(error: :file_size_not_less_than))
      expect([ resource.photo_original.attached?, ActiveStorage::Blob.count ]).to eq([ false, 0 ])
    end
  end

  describe "reading it back" do
    def tamper(at, photo:)
      blob = photo.photo_original.blob
      bytes = stored_bytes(photo.photo_original).dup
      bytes.setbyte(at, bytes.getbyte(at) ^ 0x01)
      blob.service.upload(blob.key, StringIO.new(bytes))
      photo.reload
    end

    # Offsets: the nonce starts at 0, the tag at 12, the ciphertext at 28.
    { "nonce" => 0, "tag" => 12, "ciphertext" => 28 }.each do |part, offset|
      it "refuses a file whose #{part} was changed, saying so" do
        community = create(:workspace, max_members: 20)
        author = member_in(community)
        memory = create(:memory, workspace: community, author: author, visibility: "community")
        photo = photo_on(memory, by: author)

        tamper(offset, photo:)

        expect { photo.original_bytes }.to raise_error(described_class::Unreadable, "not ours, or changed")
      end
    end

    it "refuses one cut short of its header, saying so" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      blob = photo.photo_original.blob
      blob.service.upload(blob.key, StringIO.new(stored_bytes(photo.photo_original).byteslice(0, 10)))

      expect { photo.reload.original_bytes }.to raise_error(described_class::Unreadable, "too short")
    end

    it "refuses one with its header whole but its ciphertext cut" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      blob = photo.photo_original.blob
      blob.service.upload(blob.key, StringIO.new(stored_bytes(photo.photo_original).byteslice(0, 40)))

      expect { photo.reload.original_bytes }.to raise_error(described_class::Unreadable, "not ours, or changed")
    end

    it "is bound to its contributor: the same ciphertext under someone else's photo won't open" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      someone_else = photo_on(memory, by: member_in(community))
      blob = someone_else.photo_original.blob
      blob.service.upload(blob.key, StringIO.new(stored_bytes(photo.photo_original)))

      expect { someone_else.reload.original_bytes }.to raise_error(described_class::Unreadable)
      expect(photo.original_bytes).to eq(jpeg_with_location)
    end

    it "derives its key from the app's encryption key, apart from what Active Record encrypts with it" do
      expect(described_class.key.bytesize).to eq(32)
      expect(described_class.key).not_to eq(ActiveRecord::Encryption.key_generator.derive_key_from(ActiveRecord::Encryption.config.primary_key))
    end
  end

  describe "rotating the key" do
    it "still opens an original encrypted under an old key the app still holds" do
      old_key = "a" * 32
      new_key = "b" * 32

      sealed = with_primary_keys(old_key) { described_class.encrypt("bytes", owner_id: 7) }

      expect(with_primary_keys(old_key, new_key) { described_class.decrypt(sealed, owner_id: 7) }).to eq("bytes")
    end

    it "encrypts with the newest key, so it opens with that key alone" do
      old_key = "a" * 32
      new_key = "b" * 32

      sealed = with_primary_keys(old_key, new_key) { described_class.encrypt("bytes", owner_id: 7) }

      expect(with_primary_keys(new_key) { described_class.decrypt(sealed, owner_id: 7) }).to eq("bytes")
      expect { with_primary_keys(old_key) { described_class.decrypt(sealed, owner_id: 7) } }.to raise_error(described_class::Unreadable)
    end

    it "counts the originals encrypted with a key the app no longer holds" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      old_key = "a" * 32
      new_key = "b" * 32

      with_primary_keys(old_key) { photo_on(memory, by: author) }
      with_primary_keys(new_key) { photo_on(memory, by: author) }

      expect(with_primary_keys(old_key, new_key) { described_class.unreadable_count }).to eq(0)
      expect(with_primary_keys(new_key) { described_class.unreadable_count }).to eq(1)
    end

    it "counts every original when the app has no encryption key at all" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo_on(memory, by: author)
      config = ActiveRecord::Encryption.config
      kept = config.primary_key

      config.primary_key = nil

      expect(described_class.unreadable_count).to eq(1)
    ensure
      config.primary_key = kept
    end
  end

  describe "letting it go" do
    it "stays its owner's when the photo comes off the memory" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = photo_on(memory, by: author)
      original = photo.photo_original

      perform_enqueued_jobs { photo.destroy! }

      expect(gone?(original)).to be(false)
    end

    it "stays its owner's after the 90-day purge of a deleted memory, row and file" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      original = photo_on(memory, by: author).photo_original
      travel_to(91.days.ago) { memory.discard! }

      perform_enqueued_jobs { Memory.purge_deleted }

      expect(gone?(original)).to be(false)
    end

    it "stays whole, row and file, when the purge rolls back" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      original = photo_on(memory, by: author).photo_original
      travel_to(91.days.ago) { memory.discard! }
      allow(Memory).to receive(:purge_if_still_deleted).and_wrap_original do |purge, target, **options|
        Memory.transaction do
          purge.call(target, **options)
          raise ActiveRecord::Rollback
        end
      end

      perform_enqueued_jobs { Memory.purge_deleted }

      expect([ ActiveStorage::Blob.exists?(original.blob.id), original.blob.service.exist?(original.blob.key) ]).to eq([ true, true ])
      expect(MemoryResource.find(original.record_id).photo_original).to be_attached
    end

    it "stays its owner's after the purge of a private memory they left behind, row and file" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)

      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")
      original = photo_on(private_memory, by: author).photo_original
      community.memberships.find_by!(user: author).leave!

      perform_enqueued_jobs { Memory.purge_left_behind(now: 91.days.from_now) }

      expect(gone?(original)).to be(false)
    end

    it "goes when its contributor's account is deleted, row and file, while the cleaned photo stays, credited" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      contributor = member_in(community)
      photo = photo_on(memory, by: contributor)
      original = photo.photo_original

      contributor.request_deletion!
      perform_enqueued_jobs { contributor.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute) }

      expect(gone?(original)).to be(true)
      expect(photo.reload).to have_attributes(original_content_type: nil, original_key_fingerprint: nil)
      expect(photo.photo).to be_attached
    end

    it "stays whole, row and file, when the account deletion rolls back" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      contributor = member_in(community)
      photo = photo_on(memory, by: contributor)
      original = photo.photo_original
      contributor.request_deletion!
      allow(contributor).to receive(:scrub!).and_raise(ActiveRecord::ActiveRecordError, "disk full")

      perform_enqueued_jobs do
        expect { contributor.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute) }.to raise_error(ActiveRecord::ActiveRecordError)
      end

      expect([ ActiveStorage::Blob.exists?(original.blob.id), original.blob.service.exist?(original.blob.key) ]).to eq([ true, true ])
      expect(photo.reload.photo_original).to be_attached
      expect(photo.original_bytes).to eq(jpeg_with_location)
    end
  end

  describe "keeping a reflection as one's own memory" do
    it "copies the writer's original as a new ciphertext: the same bytes inside, different bytes stored" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      writer = member_in(community)
      reflection = memory.add_reflection(by: writer, body: "I was there")
      theirs = photo_on(memory, by: writer, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic")
      memory.discard!

      copy = reflection.keep_as_memory!.resources.find(&:kind_photo?)

      expect(stored_bytes(copy.photo_original)).not_to eq(stored_bytes(theirs.photo_original))
      expect(copy.original_bytes).to eq(theirs.original_bytes)
      expect(copy.original_bytes).to eq(heic_with_location)
      expect(copy.original_content_type).to eq("image/heic")
      expect(embedded_location?(copy.photo.download)).to be(false)
    end
  end
end
