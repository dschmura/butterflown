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
end
