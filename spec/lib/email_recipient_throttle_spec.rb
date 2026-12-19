require "rails_helper"

RSpec.describe EmailRecipientThrottle do
  # Test env defaults to :null_store, which makes Rails.cache.increment return nil
  # and the throttle's fail-open path always returns true. Swap to :memory_store
  # for these specs so we can actually exercise the cap.
  around do |ex|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    ex.run
  ensure
    Rails.cache = original
  end

  describe ".allow!" do
    it "allows the first CAP sends, then blocks" do
      email = "alice@example.com"
      results = (described_class::CAP + 1).times.map { described_class.allow!(email, kind: :verification) }

      expect(results.first(described_class::CAP)).to all(be true)
      expect(results.last).to be false
    end

    it "applies the per-kind policy for :magic_link (5 sends per 15 minutes)" do
      email = "alice@example.com"
      policy = described_class::KIND_POLICIES.fetch(:magic_link)
      expect(policy).to eq(cap: 5, window: 15.minutes)

      results = (policy[:cap] + 1).times.map { described_class.allow!(email, kind: :magic_link) }
      expect(results.first(policy[:cap])).to all(be true)
      expect(results.last).to be false
    end

    it "tracks separate buckets per kind for the same recipient" do
      email = "alice@example.com"
      described_class::CAP.times { described_class.allow!(email, kind: :verification) }

      # Verification bucket is exhausted; collision_alert should still allow.
      expect(described_class.allow!(email, kind: :verification)).to be false
      expect(described_class.allow!(email, kind: :collision_alert)).to be true
    end

    it "treats addresses that normalize to the same canonical form as the same recipient" do
      # NFD vs NFC encoding of the same visual address must share a bucket;
      # otherwise an attacker could bypass the cap by sending alternating forms.
      nfc = "café@example.com"
      nfd = "caf" + "é" + "@example.com"

      described_class::CAP.times { described_class.allow!(nfc, kind: :verification) }
      expect(described_class.allow!(nfd, kind: :verification)).to be false
    end

    it "treats case differences as the same recipient" do
      described_class::CAP.times { described_class.allow!("Alice@Example.com", kind: :verification) }
      expect(described_class.allow!("alice@example.com", kind: :verification)).to be false
    end

    it "allows again after the window expires" do
      email = "alice@example.com"
      described_class::CAP.times { described_class.allow!(email, kind: :verification) }
      expect(described_class.allow!(email, kind: :verification)).to be false

      travel described_class::WINDOW + 1.minute do
        expect(described_class.allow!(email, kind: :verification)).to be true
      end
    end

    it "fails open if the cache backend cannot increment (returns nil)" do
      # null_store returns nil from increment; under that condition we want sends
      # to go through (degraded throttle is better than dropped mail).
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::NullStore.new

      expect(described_class.allow!("alice@example.com", kind: :verification)).to be true
    ensure
      Rails.cache = original
    end
  end

  describe "invitations" do
    def invitation_limit(value)
      allow(Rails.configuration.x.invitations).to receive(:recipient_daily_limit).and_return(value)
    end

    def invite!(email, workspace)
      described_class.allow!(email, kind: :invitation, workspace: workspace)
    end

    it "follows the setting" do
      workspace = build_stubbed(:workspace)
      invitation_limit(2)

      results = Array.new(3) { invite!("alice@example.com", workspace) }

      expect(results).to eq([ true, true, false ])
    end

    it "allows 3 by default, then refuses" do
      workspace = build_stubbed(:workspace)

      results = Array.new(4) { invite!("alice@example.com", workspace) }

      expect(results).to eq([ true, true, true, false ])
    end

    it "counts each workspace separately" do
      first = build_stubbed(:workspace)
      second = build_stubbed(:workspace)
      3.times { invite!("alice@example.com", first) }

      expect(invite!("alice@example.com", second)).to be true
    end

    it "refuses to count invitations without a workspace" do
      project = build_stubbed(:project)

      expect { described_class.allow!("alice@example.com", kind: :invitation) }.to raise_error(ArgumentError)
      expect { invite!("alice@example.com", project) }.to raise_error(ArgumentError)
    end

    it "counts an address however it is written" do
      workspace = build_stubbed(:workspace)
      3.times { invite!("Alice@Example.com", workspace) }

      expect(invite!("  alice@example.com ", workspace)).to be false
    end

    it "keeps the first send's window" do
      workspace = build_stubbed(:workspace)
      started = Time.current
      invite!("alice@example.com", workspace)
      refused = travel(12.hours) do
        2.times { invite!("alice@example.com", workspace) }
        invite!("alice@example.com", workspace)
      end

      allowed = travel_to(started + 25.hours) { invite!("alice@example.com", workspace) }

      expect(refused).to be false
      expect(allowed).to be true
    end
  end

  describe ".reset!" do
    it "clears the recipient's counter for a kind" do
      email = "alice@example.com"
      described_class::CAP.times { described_class.allow!(email, kind: :verification) }
      expect(described_class.allow!(email, kind: :verification)).to be false

      described_class.reset!(email, kind: :verification)
      expect(described_class.allow!(email, kind: :verification)).to be true
    end
  end

  describe ".cache_key" do
    it "is deterministic for canonically-equivalent inputs" do
      a = described_class.cache_key("Alice@Example.com", :verification)
      b = described_class.cache_key("  alice@example.com  ", :verification)
      expect(a).to eq(b)
    end

    it "differs across kinds" do
      verification = described_class.cache_key("alice@example.com", :verification)
      collision = described_class.cache_key("alice@example.com", :collision_alert)
      expect(verification).not_to eq(collision)
    end

    it "keeps other kinds' keys unchanged" do
      expect(described_class.cache_key("a@b.c", :magic_link))
        .to eq("email_recipient_throttle:magic_link:d648b243a3e817eaa3309e00e183483f2867baadf522099f0c2121770536b25a")
    end

    it "does not include the raw email address (privacy)" do
      key = described_class.cache_key("alice@example.com", :verification)
      expect(key).not_to include("alice@example.com")
      expect(key).to start_with("email_recipient_throttle:verification:")
    end
  end
end
