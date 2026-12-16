require "rails_helper"

RSpec.describe StoredFile::DeclaredUpload do
  def declared(bytes = "plain bytes", stored_file_id: 1, byte_size: bytes.bytesize, checksum: OpenSSL::Digest::MD5.base64digest(bytes))
    described_class.new(stored_file_id:, byte_size:, checksum:)
  end

  # What a web server hands over: read once from the front, with no size and no path.
  def arriving(bytes, pieces_asked_for: [], fails_after: nil)
    source = StringIO.new(bytes)
    Object.new.tap do |io|
      io.define_singleton_method(:read) do |length = nil, buffer = nil|
        pieces_asked_for << length
        raise EOFError, "the client went away" if fails_after && pieces_asked_for.size > fails_after

        source.read(length, buffer)
      end
    end
  end

  def named_files_made
    made = []
    allow(Tempfile).to receive(:create).and_wrap_original do |original, *args, **options, &block|
      original.call(*args, **options) { |file| made << file.path and block.call(file) }
    end
    made
  end

  describe "#token" do
    it "reads back as what was declared" do
      upload = declared

      expect(described_class.from_token(upload.token)).to eq(upload)
    end

    it "is nothing once altered, missing, or signed for another purpose" do
      token = declared.token
      other_purpose = ActiveStorage.verifier.generate(declared.to_h, purpose: :blob_token)

      [ "#{token}x", token.swapcase, nil, "", [ token ], other_purpose ].each do |refused|
        expect(described_class.from_token(refused)).to be_nil
      end
    end

    it "lasts an hour, since it is read only once a slow upload has arrived whole" do
      token = declared.token

      travel_to(59.minutes.from_now) { expect(described_class.from_token(token)).to be_present }
      travel_to(61.minutes.from_now) { expect(described_class.from_token(token)).to be_nil }
    end
  end

  describe "#received" do
    it "yields the bytes in a file with a path, gone once the block ends" do
      made = named_files_made

      read = declared.received(arriving("plain bytes")) { |plain| plain.rewind && File.binread(plain.path) }

      expect(read).to eq("plain bytes")
      expect(File.exist?(made.sole)).to be(false)
    end

    it "takes an empty file declared as empty, from a request with no body" do
      expect(declared("").received(nil) { |plain| plain.size }).to eq(0)
    end

    it "refuses more bytes than were declared, without reading the rest" do
      asked = []
      bytes = "x" * (StoredFile::Original::CHUNK_BYTES * 3)
      upload = declared(bytes, byte_size: StoredFile::Original::CHUNK_BYTES)

      expect { |block| expect { upload.received(arriving(bytes, pieces_asked_for: asked), &block) }.to raise_error(described_class::TooLarge) }.not_to yield_control

      expect(asked).to eq([ StoredFile::Original::CHUNK_BYTES ] * 2)
    end

    it "refuses fewer bytes than were declared" do
      expect { |block| expect { declared("plain bytes").received(arriving("plain"), &block) }.to raise_error(described_class::Mismatched) }.not_to yield_control
    end

    it "refuses fewer bytes even when the checksum is theirs" do
      upload = declared("plain", byte_size: "plain bytes".bytesize)

      expect { upload.received(arriving("plain")) { } }.to raise_error(described_class::Mismatched)
    end

    it "refuses as many bytes as were declared with another checksum" do
      expect { |block| expect { declared("plain bytes").received(arriving("other bytes"), &block) }.to raise_error(described_class::Mismatched) }.not_to yield_control
    end

    it "leaves no file behind when the bytes are refused, the sender goes away, or the block raises" do
      made = named_files_made
      bytes = "x" * (StoredFile::Original::CHUNK_BYTES * 2)

      expect { declared("plain").received(arriving("plain bytes")) { } }.to raise_error(described_class::TooLarge)
      expect { declared(bytes).received(arriving(bytes, fails_after: 1)) { } }.to raise_error(EOFError)
      expect { declared.received(arriving("plain bytes")) { raise IOError, "closed" } }.to raise_error(IOError)

      expect(made.size).to eq(3)
      expect(made.select { File.exist?(it) }).to be_empty
    end
  end
end
