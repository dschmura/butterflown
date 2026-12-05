require "rails_helper"

RSpec.describe FormDraftKey do
  describe ".for" do
    it "derives a stable 32-byte key per user" do
      user = create(:user)

      expect(described_class.for(user).bytesize).to eq(32)
      expect(described_class.for(user)).to eq(described_class.for(user))
    end

    it "derives different keys for different users" do
      user = create(:user)
      other = create(:user)

      expect(described_class.for(user)).not_to eq(described_class.for(other))
    end

    it "uses the Rails key generator (participates in secret rotation)" do
      user = create(:user)
      allow(Rails.application.key_generator).to receive(:generate_key).and_call_original

      described_class.for(user)

      expect(Rails.application.key_generator)
        .to have_received(:generate_key).with("form-draft:#{user.id}", 32).once
    end
  end

  describe ".for_session" do
    it "derives a 32-byte key per session through the key generator, so a new sign-in can't read an old draft" do
      user = create(:user)
      first = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1")
      second = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1")

      allow(Rails.application.key_generator).to receive(:generate_key).and_call_original
      expect(Rails.application.key_generator)
        .to receive(:generate_key).with("form-draft-session:#{first.id}", 32).at_least(:once).and_call_original
      expect(described_class.for_session(first).bytesize).to eq(32)
      expect(described_class.for_session(first)).not_to eq(described_class.for_session(second))
      expect(described_class.for_session(first)).not_to eq(described_class.for(user))
      expect(described_class.session_scope_for(first)).to match(/\A\h{8}\z/)
      expect(described_class.session_scope_for(first)).not_to eq(described_class.session_scope_for(second))
    end
  end

  describe ".scope_for" do
    it "returns a short stable hex digest" do
      user = create(:user)

      expect(described_class.scope_for(user)).to match(/\A\h{8}\z/)
      expect(described_class.scope_for(user)).to eq(described_class.scope_for(user))
    end

    it "returns a distinct digest per user" do
      user = create(:user)
      other = create(:user)

      expect(described_class.scope_for(user)).not_to eq(described_class.scope_for(other))
    end

    it "is domain-separated from the key (HMAC, not a bare hash)" do
      user = create(:user)

      scope = described_class.scope_for(user)

      expect(scope)
        .to eq(OpenSSL::HMAC.hexdigest("SHA256", described_class.for(user), "form-draft-scope").first(8))
    end
  end
end
