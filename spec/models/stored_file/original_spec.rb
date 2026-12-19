require "rails_helper"

RSpec.describe StoredFile::Original do
  it "round-trips bytes for the same stored file" do
    sealed = described_class.encrypt("bytes", stored_file_id: 7)

    expect(described_class.decrypt(sealed, stored_file_id: 7)).to eq("bytes")
  end

  it "refuses to open under another stored file" do
    sealed = described_class.encrypt("bytes", stored_file_id: 7)

    expect { described_class.decrypt(sealed, stored_file_id: 8) }.to raise_error(described_class::Unreadable)
  end

  it "uses a fresh nonce every time" do
    first = described_class.encrypt("bytes", stored_file_id: 7)
    second = described_class.encrypt("bytes", stored_file_id: 7)

    expect(first).not_to eq(second)
  end

  it "reads with an older key after rotation" do
    old_key = "a" * 32
    new_key = "b" * 32
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ old_key ])
    old_fingerprint = described_class.fingerprint(described_class.key)
    sealed = described_class.encrypt("bytes", stored_file_id: 7)

    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ old_key, new_key ])

    expect(described_class.decrypt(sealed, stored_file_id: 7)).to eq("bytes")
    expect(described_class.fingerprint(described_class.key)).not_to eq(old_fingerprint)
  end

  it "encrypts with the newest key" do
    old_key = "a" * 32
    new_key = "b" * 32
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ old_key, new_key ])
    sealed = described_class.encrypt("bytes", stored_file_id: 7)

    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ old_key ])

    expect { described_class.decrypt(sealed, stored_file_id: 7) }.to raise_error(described_class::Unreadable)
  end

  it "derives a key no other use of the primary key shares" do
    primary = "a" * 32
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ primary ])
    key_for_another_use = ActiveRecord::Encryption.key_generator.derive_key_from("#{primary}|another use", length: 32)

    expect(described_class::KEY_INFO).to eq("stored file originals")
    expect(described_class.key).not_to eq(key_for_another_use)
  end

  it "refuses a changed byte" do
    sealed = described_class.encrypt("bytes", stored_file_id: 7)
    changed = sealed.dup.force_encoding(Encoding::BINARY)
    changed.setbyte(-1, changed.getbyte(-1) ^ 1)

    expect { described_class.decrypt(changed, stored_file_id: 7) }.to raise_error(described_class::Unreadable)
  end

  describe ".unreadable_count" do
    def sealed_under(fingerprint)
      create(:stored_file).seal_upload!(StringIO.new("bytes")).tap { it.update_columns(original_key_fingerprint: fingerprint) }
    end

    def without_encryption(setting)
      config = ActiveRecord::Encryption.config
      kept = config.public_send(setting)
      config.public_send("#{setting}=", nil)
      ActiveRecord::Encryption.with_encryption_context(key_generator: ActiveRecord::Encryption::KeyGenerator.new) { yield }
    ensure
      config.public_send("#{setting}=", kept)
    end

    it "counts files sealed with a key the app no longer holds, and not files with no fingerprint" do
      sealed_under(described_class.fingerprint(described_class.key))
      sealed_under("0" * 16)
      create(:stored_file)

      expect(described_class.unreadable_count).to eq(1)
    end

    it "counts a sealed original as it does a sealed upload" do
      stored_file = create(:stored_file, original_key_fingerprint: "0" * 16)
      stored_file.original.attach(io: StringIO.new(described_class.encrypt("bytes", stored_file_id: stored_file.id)), **described_class::STORED_AS)

      expect(described_class.unreadable_count).to eq(1)
    end

    it "leaves out a file refused by the version before, which purged its upload and kept the fingerprint" do
      refused = sealed_under("0" * 16)
      refused.upload.purge

      expect(described_class.unreadable_count).to eq(0)
    end

    it "counts nothing for a file sealed with an older key that is still held" do
      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32 ])
      older = described_class.fingerprint(described_class.key)
      sealed_under(older)

      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32, "b" * 32 ])

      expect(described_class.unreadable_count).to eq(0)
    end

    %i[primary_key key_derivation_salt].each do |setting|
      it "holds no key, so counts every fingerprinted file, when the #{setting} is not configured" do
        sealed_under("0" * 16)
        create(:stored_file)

        without_encryption(setting) do
          expect(described_class.unreadable_count).to eq(1)
          expect { described_class.key }.to raise_error(ActiveRecord::Encryption::Errors::Configuration)
        end
      end

      it "counts none, when the #{setting} is not configured and nothing is sealed" do
        create(:stored_file)

        without_encryption(setting) { expect(described_class.unreadable_count).to eq(0) }
      end
    end

    it "reads fingerprints through an index" do
      indexes = ActiveRecord::Base.connection.indexes(:stored_files)

      expect(indexes.map(&:columns)).to include([ "original_key_fingerprint" ])
    end
  end

  describe "sealing a file in pieces" do
    def sealed_file_of(bytes)
      Tempfile.create("plain", binmode: true) do |plain|
        plain.write(bytes)
        plain.flush
        described_class.encrypt_file(plain.path, stored_file_id: 7)
      end
    end

    def rss_kilobytes = Integer(IO.popen([ "ps", "-o", "rss=", "-p", Process.pid.to_s ], &:read).strip)

    # The highest resident size a second thread sees while the block runs, less the size before it.
    # The collector is off, so a piece left behind counts as held rather than depending on when the collector runs.
    def peak_growth_kilobytes
      before = rss_kilobytes
      peak = before
      running = true
      sampler = Thread.new { (peak = [ peak, rss_kilobytes ].max) && sleep(0.01) while running }
      GC.disable
      yield
      running = false
      sampler.join
      [ peak, rss_kilobytes ].max - before
    ensure
      GC.enable
    end

    it "round-trips a file, as the same nonce, tag and ciphertext the whole-string sealer writes" do
      sealed = sealed_file_of("bytes")

      opened = described_class.decrypt_file(sealed, stored_file_id: 7)

      expect(opened.read).to eq("bytes")
      expect(described_class.decrypt(sealed.tap(&:rewind).read, stored_file_id: 7)).to eq("bytes")
    ensure
      [ sealed, opened ].compact.each(&:close!)
    end

    # Reports, at each piece decryption reads, whether any file made since it began still has a name on disk.
    def reading_while_named(sealed, made)
      reader = SimpleDelegator.new(sealed)
      named = []
      reader.define_singleton_method(:read) { |*args| __getobj__.read(*args).tap { named << made.any? { File.exist?(it) } } }
      [ reader, named ]
    end

    it "opens a file that has no name on disk while it is decrypted or after, keeping only its descriptor" do
      sealed = sealed_file_of("bytes" * 1.megabyte)
      made = []
      allow(Tempfile).to receive(:new).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { made << it.path } }
      reader, named = reading_while_named(sealed, made)

      opened = described_class.decrypt_file(reader, stored_file_id: 7)

      expect(made.size).to eq(1)
      expect(named.drop(1)).to all(be(false)).and(satisfy { it.size > 2 })
      expect(File.exist?(made.first)).to be(false)
      expect(opened.read).to eq("bytes" * 1.megabyte)
    ensure
      [ sealed, opened ].compact.each(&:close!)
    end

    it "opens in pieces what the whole-string sealer sealed" do
      sealed = Tempfile.new("sealed", binmode: true).tap { it.write(described_class.encrypt("bytes", stored_file_id: 7)) }

      opened = described_class.decrypt_file(sealed, stored_file_id: 7)

      expect(opened.read).to eq("bytes")
    ensure
      [ sealed, opened ].compact.each(&:close!)
    end

    it "round-trips an empty file" do
      sealed = sealed_file_of("")

      opened = described_class.decrypt_file(sealed, stored_file_id: 7)

      expect(opened.read).to eq("")
    ensure
      [ sealed, opened ].compact.each(&:close!)
    end

    it "refuses a changed byte, another stored file, and a file empty or too short to hold its nonce and tag" do
      sealed = sealed_file_of("bytes" * 1_000)
      sealed.seek(-1, IO::SEEK_END)
      last = sealed.read.getbyte(0)
      changed = Tempfile.new("changed", binmode: true).tap { it.write(File.binread(sealed.path).byteslice(0...-1) + (last ^ 1).chr) }
      short = Tempfile.new("short", binmode: true).tap { it.write("x" * 27) }
      empty = Tempfile.new("empty", binmode: true)

      refusals = [ [ changed, 7 ], [ sealed, 8 ], [ short, 7 ], [ empty, 7 ] ].map do |io, id|
        described_class.decrypt_file(io, stored_file_id: id)
      rescue described_class::Unreadable => error
        error.class
      end

      expect(refusals).to all(eq(described_class::Unreadable))
    ensure
      [ sealed, changed, short, empty ].compact.each(&:close!)
    end

    it "opens in pieces with an older key after rotation" do
      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32 ])
      sealed = sealed_file_of("bytes")
      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32, "b" * 32 ])

      opened = described_class.decrypt_file(sealed, stored_file_id: 7)

      expect(opened.read).to eq("bytes")
    ensure
      [ sealed, opened ].compact.each(&:close!)
    end

    it "round-trips a 120 MB file without its process growing by 64 MB" do
      plain = Tempfile.new("long", binmode: true)
      piece = Random.bytes(1.megabyte)
      120.times { plain.write(piece) }
      plain.flush
      GC.start

      sealed = opened = nil
      growth = peak_growth_kilobytes do
        sealed = described_class.encrypt_file(plain.path, stored_file_id: 7)
        opened = described_class.decrypt_file(sealed, stored_file_id: 7)
      end

      expect(Digest::SHA256.new.tap { |digest| opened.each(nil, 1.megabyte) { digest << it } }).to eq(Digest::SHA256.file(plain.path))
      expect(growth).to be < 64.megabytes / 1.kilobyte
    ensure
      [ plain, sealed, opened ].compact.each(&:close!)
    end
  end
end
