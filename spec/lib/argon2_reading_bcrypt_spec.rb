require "rails_helper"

RSpec.describe Argon2ReadingBcrypt do
  def bcrypt_digest(password) = BCrypt::Password.create(password, cost: BCrypt::Engine::MIN_COST).to_s

  it "hashes a new password with Argon2" do
    expect(described_class.new.hash_password("a long passphrase")).to start_with("$argon2")
  end

  it "verifies a password against its Argon2 digest" do
    algorithm = described_class.new
    digest = algorithm.hash_password("a long passphrase")

    expect([ algorithm.verify_password("a long passphrase", digest), algorithm.verify_password("wrong", digest) ]).to eq([ true, false ])
  end

  it "verifies a password against a BCrypt digest written before it" do
    algorithm = described_class.new
    digest = bcrypt_digest("a long passphrase")

    expect([ algorithm.verify_password("a long passphrase", digest), algorithm.verify_password("wrong", digest) ]).to eq([ true, false ])
  end

  it "reads each digest's salt in its own format" do
    algorithm = described_class.new
    argon2 = algorithm.hash_password("a long passphrase")
    bcrypt = bcrypt_digest("a long passphrase")

    expect([ algorithm.password_salt(argon2), algorithm.password_salt(bcrypt) ])
      .to eq([ Argon2::HashFormat.new(argon2).salt, BCrypt::Password.new(bcrypt).salt ])
  end

  it "calls a BCrypt digest outdated and an Argon2 one current" do
    algorithm = described_class.new

    expect([ algorithm.outdated?(bcrypt_digest("x")), algorithm.outdated?(algorithm.hash_password("x")) ]).to eq([ true, false ])
  end

  it "tells apart passwords that differ only past BCrypt's 72 bytes" do
    algorithm = described_class.new
    shared = "a" * 72
    digest = algorithm.hash_password("#{shared}one")

    expect(algorithm.verify_password("#{shared}two", digest)).to be(false)
  end

  describe "#pay_for_failure" do
    it "pays both hashes when there is no digest, so a missing account costs what an existing one does" do
      algorithm = described_class.new
      algorithm.pay_for_failure("warm", nil)
      allow(Argon2::Password).to receive(:new).and_call_original
      allow(BCrypt::Password).to receive(:new).and_call_original

      algorithm.pay_for_failure("a guess", nil)

      expect(Argon2::Password).to have_received(:new)
      expect(BCrypt::Password).to have_received(:new)
    end

    it "pays the Argon2 hash a BCrypt digest's check skipped" do
      algorithm = described_class.new
      digest = bcrypt_digest("a long passphrase")
      algorithm.pay_for_failure("warm", nil)
      allow(Argon2::Password).to receive(:new).and_call_original
      allow(BCrypt::Password).to receive(:new).and_call_original

      algorithm.pay_for_failure("a guess", digest)

      expect(Argon2::Password).to have_received(:new)
      expect(BCrypt::Password).not_to have_received(:new)
    end

    it "pays the BCrypt check an Argon2 digest's check skipped" do
      algorithm = described_class.new
      digest = algorithm.hash_password("a long passphrase")
      algorithm.pay_for_failure("warm", nil)
      allow(Argon2::Password).to receive(:new).and_call_original
      allow(BCrypt::Password).to receive(:new).and_call_original

      algorithm.pay_for_failure("a guess", digest)

      expect(Argon2::Password).not_to have_received(:new)
      expect(BCrypt::Password).to have_received(:new)
    end
  end

  describe "#upgradable?" do
    it "upgrades a BCrypt digest, not an Argon2 one" do
      algorithm = described_class.new

      expect([ algorithm.upgradable?(bcrypt_digest("x"), "x"), algorithm.upgradable?(algorithm.hash_password("x"), "x") ]).to eq([ true, false ])
    end

    it "leaves a BCrypt digest alone for a password past the 72 bytes BCrypt read, which may not be the one it stored" do
      algorithm = described_class.new

      expect(algorithm.upgradable?(bcrypt_digest("a" * 72), "a" * 73)).to be(false)
    end
  end
end
