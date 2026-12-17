require "rails_helper"

RSpec.describe AuthenticationMailer, type: :mailer do
  describe "#verification_email" do
    def unverified_authentication(user = create(:user, :no_authentications))
      create(:authentication, user: user, verified_at: nil)
    end

    it "sends to the user's email" do
      user = create(:user, :no_authentications)
      authentication = unverified_authentication(user)

      mail = described_class.verification_email(authentication)

      expect(mail.to).to eq([ user.email_address ])
    end

    it "includes the verification link" do
      authentication = unverified_authentication

      mail = described_class.verification_email(authentication)

      expect(mail.body.encoded).to include(email_verification_path)
    end
  end

  describe "#email_change_verification" do
    def user_changing_to(address)
      create(:user).tap { |user| User::EmailChange.new(user).initiate!(address) }
    end

    it "sends the link to the pending address" do
      user = user_changing_to("new@example.com")

      described_class.email_change_verification(user).deliver_now

      expect(ActionMailer::Base.deliveries.sole.to).to eq([ "new@example.com" ])
    end

    it "sends nothing when another account uses the address, and spends none of its budget" do
      user = user_changing_to("new@example.com")
      create(:user, email_address: "new@example.com")
      allow(EmailRecipientThrottle).to receive(:allow!).and_call_original

      described_class.email_change_verification(user).deliver_now

      expect(ActionMailer::Base.deliveries).to be_empty
      expect(EmailRecipientThrottle).not_to have_received(:allow!)
    end

    it "sends nothing when the change was cancelled before the job ran" do
      user = user_changing_to("new@example.com")
      User::EmailChange.new(user).cancel!

      described_class.email_change_verification(user).deliver_now

      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "sends one address three links an hour" do
      count_rate_limits_in_memory
      users = Array.new(4) { user_changing_to("new@example.com") }

      users.each { |user| described_class.email_change_verification(user).deliver_now }

      expect(ActionMailer::Base.deliveries.size).to eq(3)
    end
  end

  describe "#email_change_notification" do
    it "sends nothing when the change was cancelled before the job ran" do
      user = create(:user).tap { |u| User::EmailChange.new(u).initiate!("new@example.com") }
      User::EmailChange.new(user).cancel!

      described_class.email_change_notification(user).deliver_now

      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end

  describe "#link_verification_email" do
    def google_link_mail
      user = create(:user, :no_authentications, first_name: "Alice", email_address: "alice@home.com")
      authentication = user.authentications.create!(
        provider: "google",
        uid: "12345",
        email: "alice.work@gmail.com",
        verified_at: nil
      )
      described_class.link_verification_email(authentication)
    end

    it "addresses the OAuth-returned email, not the primary email" do
      mail = google_link_mail

      expect(mail.to).to eq([ "alice.work@gmail.com" ])
    end

    it "names the provider in the subject" do
      mail = google_link_mail

      expect(mail.subject).to include("Google")
    end

    it "names the app in the subject" do
      mail = google_link_mail

      expect(mail.subject).to include(I18n.t("application.name"))
    end

    it "includes the verification URL in the body, with the token in the query string" do
      mail = google_link_mail

      expect(mail.body.encoded).to include("/connected_accounts/verify?token=")
    end

    it "addresses the user by first name" do
      mail = google_link_mail

      expect(mail.body.encoded).to include("Alice")
    end

    it "renders both HTML and text parts" do
      mail = google_link_mail

      expect(mail.html_part).to be_present
      expect(mail.text_part).to be_present
    end

    it "wraps the HTML in a <html lang='en'> element (WCAG 3.1.1)" do
      mail = google_link_mail

      expect(mail.html_part.body.encoded).to include('<html lang="en">')
    end

    it "includes a preheader snippet for inbox preview" do
      mail = google_link_mail

      html = mail.html_part.body.encoded
      preheader_match = html.match(/<span[^>]*class="preheader"[^>]*>([^<]*)<\/span>/)
      expect(preheader_match).not_to be_nil, "expected a <span class='preheader'> snippet near the top of the body"
      expect(preheader_match[1].strip).to be_present
    end

    it "renders exactly one <html> element (layout-wrapped, not nested)" do
      mail = google_link_mail

      expect(mail.html_part.body.encoded.scan(/<html[^>]*>/i).length).to eq(1)
    end
  end

  describe "#collision_alert" do
    def collision_alert_to_alice
      legitimate_user = create(:user, first_name: "Alice", email_address: "alice@example.com")
      described_class.collision_alert(legitimate_user, "Google")
    end

    it "addresses the legitimate owner of the OAuth identity" do
      mail = collision_alert_to_alice

      expect(mail.to).to eq([ "alice@example.com" ])
    end

    it "names the provider in the subject" do
      mail = collision_alert_to_alice

      expect(mail.subject).to include("Google")
    end

    it "names the app in the subject" do
      mail = collision_alert_to_alice

      expect(mail.subject).to include(I18n.t("application.name"))
    end

    it "addresses the user by first name" do
      mail = collision_alert_to_alice

      expect(mail.body.encoded).to include("Alice")
    end

    it "links to the connected accounts page" do
      mail = collision_alert_to_alice

      expect(mail.body.encoded).to include("/settings/connected_accounts")
    end

    it "renders both HTML and text parts" do
      mail = collision_alert_to_alice

      expect(mail.html_part).to be_present
      expect(mail.text_part).to be_present
    end

    it "wraps the HTML in a <html lang='en'> element (WCAG 3.1.1)" do
      mail = collision_alert_to_alice

      expect(mail.html_part.body.encoded).to include('<html lang="en">')
    end

    it "states the user's account is unaffected (defense-in-depth, not breach notice)" do
      mail = collision_alert_to_alice

      expect(mail.body.encoded.downcase).to include("blocked")
    end
  end
end
