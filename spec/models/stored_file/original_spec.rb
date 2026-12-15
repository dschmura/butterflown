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

  it "never shares Butterflown's derivation" do
    primary = "a" * 32
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ primary ])
    butterflown_key = ActiveRecord::Encryption.key_generator.derive_key_from("#{primary}|memory photo originals", length: 32)

    expect(described_class::KEY_INFO).to eq("stored file originals")
    expect(described_class.key).not_to eq(butterflown_key)
  end

  it "refuses a changed byte" do
    sealed = described_class.encrypt("bytes", stored_file_id: 7)
    changed = sealed.dup.force_encoding(Encoding::BINARY)
    changed.setbyte(-1, changed.getbyte(-1) ^ 1)

    expect { described_class.decrypt(changed, stored_file_id: 7) }.to raise_error(described_class::Unreadable)
  end
end
