require "rails_helper"

RSpec.describe OauthIdentity do
  def auth_hash(overrides = {})
    OmniAuth::AuthHash.new({
      provider: "google_oauth2",
      uid: "uid-123",
      info: { email: "person@example.com", first_name: "Ada", last_name: "Lovelace", image: "https://img/a.png" },
      credentials: { token: "tok", refresh_token: "rtok", expires_at: 1.hour.from_now.to_i }
    }.deep_merge(overrides))
  end

  def undeclared_providers(registry)
    registry.reject { |_strategy, entry| entry.key?(:verified_email) }.keys
  end

  it "normalizes the provider and exposes the human label" do
    identity = described_class.new(auth_hash)
    expect(identity.provider).to eq(OmniauthAdapters.normalize_provider("google_oauth2"))
    expect(identity.provider_name).to eq(Authentication.display_name_for(identity.provider))
  end

  it "exposes uid and email" do
    identity = described_class.new(auth_hash)
    expect(identity.uid).to eq("uid-123")
    expect(identity.email).to eq("person@example.com")
  end

  describe "#email_verified?" do
    it "is true when a registered provider omits the field" do
      expect(described_class.new(auth_hash).email_verified?).to be(true)
    end

    it "is false when the provider explicitly reports email_verified: false" do
      identity = described_class.new(auth_hash(info: { email_verified: false }))
      expect(identity.email_verified?).to be(false)
    end

    it "finds a verified_email declaration on every OAuth provider in the registry" do
      undeclared = undeclared_providers(Rails.application.config.x.oauth_providers)

      expect(undeclared).to be_empty,
        "OAuth providers that neither declare verified_email nor set it to nil to opt out: #{undeclared.join(', ')}"
    end

    it "accepts an opted-out provider in the registry and refuses one with no verified_email key" do
      registry = { opted_out: { name: "Opted Out", verified_email: nil }, silent: { name: "Silent" } }

      expect(undeclared_providers(registry)).to eq([ :silent ])
    end

    it "never vouches for an email through an opted-out provider" do
      allow(Rails.configuration.x).to receive(:oauth_providers)
        .and_return(opted_out: { name: "Opted Out", verified_email: nil })
      identity = described_class.new(auth_hash(provider: "opted_out", info: { email_verified: true }))

      expect(identity.email_verified?).to be(false)
    end

    it "is false for a provider the registry does not declare" do
      identity = described_class.new(auth_hash(provider: "unregistered_provider", info: { email_verified: true }))

      expect(identity.email_verified?).to be(false)
    end
  end

  describe "name fallbacks" do
    it "uses first/last name when present" do
      identity = described_class.new(auth_hash)
      expect([ identity.first_name, identity.last_name ]).to eq([ "Ada", "Lovelace" ])
    end

    it "splits a single name field into first/last" do
      identity = described_class.new(auth_hash(info: { first_name: nil, last_name: nil, name: "Grace Hopper" }))
      expect([ identity.first_name, identity.last_name ]).to eq([ "Grace", "Hopper" ])
    end

    it "falls back to 'User' when the provider supplies no usable name" do
      # OmniAuth's InfoHash computes `name` from first/last/nickname/email, so
      # the bare fallback only surfaces when all of those are blank too.
      blank = described_class.new(auth_hash(info: { first_name: nil, last_name: nil, name: nil, nickname: nil, email: nil }))
      expect([ blank.first_name, blank.last_name ]).to eq([ "User", "User" ])
    end
  end

  describe "#auth_attrs" do
    it "carries the avatar and no provider credential" do
      attrs = described_class.new(auth_hash).auth_attrs

      expect(attrs).to eq(avatar_url: "https://img/a.png")
    end

    it "is empty when the provider supplies no image" do
      attrs = described_class.new(auth_hash(info: { image: nil })).auth_attrs

      expect(attrs).to eq({})
    end
  end
end
