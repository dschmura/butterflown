require "rails_helper"

RSpec.describe Session, type: :model do
  def build_session(created_at:, last_active_at:)
    user = create(:user)
    user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1").tap do |s|
      s.update_columns(created_at: created_at, last_active_at: last_active_at)
    end
  end

  describe "#expired?" do
    it "is false for a fresh session" do
      freeze_time do
        session = build_session(created_at: Time.current, last_active_at: Time.current)

        expect(session).not_to be_expired
      end
    end

    it "is true when idle beyond the idle timeout" do
      freeze_time do
        idle = Rails.configuration.x.session.idle_timeout

        session = build_session(created_at: 1.hour.ago, last_active_at: idle.ago - 1.second)

        expect(session).to be_expired
      end
    end

    it "is true past the absolute timeout even when recently active" do
      freeze_time do
        absolute = Rails.configuration.x.session.absolute_timeout

        session = build_session(created_at: absolute.ago - 1.second, last_active_at: Time.current)

        expect(session).to be_expired
      end
    end

    it "treats a nil last_active_at as created_at (nil-safe)" do
      freeze_time do
        session = build_session(created_at: Time.current, last_active_at: nil)

        expect(session).not_to be_expired
      end
    end
  end

  describe "the user agent it keeps" do
    it "shortens one that runs past 512 bytes" do
      long = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_2) ".ljust(600, "x")

      session = create(:user).sessions.create!(user_agent: long, ip_address: "127.0.0.1")

      expect(session.reload.user_agent).to eq(long.first(512))
    end

    it "keeps one of exactly 512 bytes whole" do
      exact = "Mozilla/5.0 ".ljust(512, "x")

      session = create(:user).sessions.create!(user_agent: exact, ip_address: "127.0.0.1")

      expect(session.reload.user_agent).to eq(exact)
    end

    it "drops the half character a cut leaves behind, so the device can still be named" do
      raw_bytes = ("Mozilla/5.0 (Macintosh)" + "é" * 400).b

      session = create(:user).sessions.create!(user_agent: raw_bytes, ip_address: "127.0.0.1")

      expect(session.reload.user_agent).to be_valid_encoding
      expect(session.user_agent.bytesize).to eq(511)
      expect(session.device_label).to eq("macOS")
    end

    it "drops a byte that isn't UTF-8" do
      session = create(:user).sessions.create!(user_agent: "Mozilla/5.0 (Macintosh) F\xFCchschen".b, ip_address: "127.0.0.1")

      expect(session.reload.user_agent).to eq("Mozilla/5.0 (Macintosh) Fchschen")
    end

    it "keeps none as none" do
      session = create(:user).sessions.create!(user_agent: nil, ip_address: "127.0.0.1")

      expect(session.reload.user_agent).to be_nil
      expect(session.device_label).to eq("Unknown device")
    end
  end

  describe "the address it keeps" do
    it "keeps an ordinary one unchanged" do
      session = create(:user).sessions.create!(user_agent: "test", ip_address: "2001:db8::7")

      expect(session.reload.ip_address).to eq("2001:db8::7")
    end

    it "keeps one of exactly 45 characters" do
      longest = "ffff:ffff:ffff:ffff:ffff:ffff:255.255.255.255"

      session = create(:user).sessions.create!(user_agent: "test", ip_address: longest)

      expect(session.reload.ip_address).to eq(longest)
    end

    it "keeps none for one that runs past 45 characters" do
      session = create(:user).sessions.create!(user_agent: "test", ip_address: "fe80::1%#{"a" * 80}")

      expect(session.reload.ip_address).to be_nil
    end

    it "keeps none for something that isn't an address" do
      session = create(:user).sessions.create!(user_agent: "test", ip_address: "not-an-address")

      expect(session.reload.ip_address).to be_nil
    end
  end

  describe "#touch_last_active!" do
    it "does not write within the throttle window" do
      session = build_session(created_at: Time.current, last_active_at: Time.current)
      original = session.reload.last_active_at

      session.touch_last_active!

      expect(session.reload.last_active_at).to eq(original)
    end

    it "advances last_active_at once past the throttle window" do
      throttle = Rails.configuration.x.session.touch_throttle
      session = build_session(created_at: 1.hour.ago, last_active_at: (throttle + 1.minute).ago)
      original = session.reload.last_active_at

      session.touch_last_active!

      expect(session.reload.last_active_at).to be > original
    end
  end

  describe "#reauthenticated? / #confirm_reauthentication!" do
    def sign_in_session(user = create(:user))
      user.sessions.create!(user_agent: "t", ip_address: "127.0.0.1")
    end

    it "is false with no reauthenticated_at" do
      session = sign_in_session

      expect(session.reauthenticated?).to be(false)
    end

    it "is true within the reauth window" do
      session = sign_in_session

      session.confirm_reauthentication!

      expect(session.reload.reauthenticated?).to be(true)
    end

    it "is false once the reauth window has passed" do
      session = sign_in_session
      session.confirm_reauthentication!

      session.update_columns(reauthenticated_at: (Session.reauth_window + 1.minute).ago)

      expect(session.reload.reauthenticated?).to be(false)
    end

    it "is per-session — one session's reauth does not grant another's" do
      session = sign_in_session
      other = session.user.sessions.create!(user_agent: "t2", ip_address: "127.0.0.2")

      session.confirm_reauthentication!

      expect(other.reload.reauthenticated?).to be(false)
    end
  end

  describe "scopes" do
    it "partitions active and expired" do
      freeze_time do
        idle = Rails.configuration.x.session.idle_timeout

        active = build_session(created_at: Time.current, last_active_at: Time.current)
        expired = build_session(created_at: 1.hour.ago, last_active_at: idle.ago - 1.second)

        expect(Session.active).to include(active)
        expect(Session.active).not_to include(expired)
        expect(Session.expired).to include(expired)
        expect(Session.expired).not_to include(active)
      end
    end
  end
end
