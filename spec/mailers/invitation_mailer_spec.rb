require "rails_helper"

RSpec.describe InvitationMailer, type: :mailer do
  describe "#invite" do
    it "sends to the invitee's email" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite

      expect(mail.to).to eq([ invitation.email ])
    end

    it "includes the accept link" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite

      expect(mail.body.encoded).to include(invitation.token)
    end

    # Butterflown departs from D4 here (a product decision, 2026-11-30): the body opens with the community's own
    # invitation message, which names it. The subject still never does.
    it "opens with the community's invitation message, in both parts" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite
      message = invitation.invitable.invitation_message_for(inviter: invitation.invited_by)

      expect(mail.text_part.body.to_s).to include(message)
      expect(mail.html_part.body.to_s).to include(ERB::Util.html_escape(message))
    end
  end

  describe "#invite for project invitation" do
    def project_invitation_in(workspace)
      user = create(:user)
      create(:membership, user: user, workspace: workspace)
      create(:project, workspace: workspace, created_by: user).invitations.create!(
        email: "project-invite@example.com",
        role: Role.find_or_create_by!(slug: "viewer", workspace_id: nil) { |r| r.name = "Viewer" },
        project_role: "editor",
        invited_by: user,
        expires_at: 7.days.from_now
      )
    end

    it "does not disclose the workspace name in the subject" do
      workspace = create(:workspace)
      invitation = project_invitation_in(workspace)

      mail = described_class.with(invitation: invitation).invite

      expect(mail.subject).not_to include(workspace.name)
      expect(mail.subject).to include(I18n.t("application.name"))
    end

    it "sends to the invitee email" do
      invitation = project_invitation_in(create(:workspace))

      mail = described_class.with(invitation: invitation).invite

      expect(mail.to).to eq([ "project-invite@example.com" ])
    end
  end

  describe "#invite details" do
    it "names the app rather than the workspace in the subject" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite

      expect(mail.subject).not_to include(invitation.invitable.name)
      expect(mail.subject).to include(I18n.t("application.name"))
    end

    # By name, as the community knows them (a product decision, 2026-11-30), not by address.
    it "identifies the inviter by name in the body" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite

      expect(mail.text_part.body.to_s).to include(invitation.invited_by.full_name)
      expect(mail.text_part.body.to_s).not_to include(invitation.invited_by.email_address)
    end

    it "includes the decline link" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite

      expect(mail.body.encoded).to include("decline")
    end

    it "says how many days the configured lifetime gives, in both parts" do
      allow(Rails.configuration.x.invitations).to receive(:lifetime).and_return(14.days)
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite

      expected = I18n.t("invitation_mailer.invite.expiry_note", days: 14)
      expect(expected).to include("14 days")
      expect([ mail.html_part.body.decoded, mail.text_part.body.decoded ]).to all(include(expected))
    end
  end

  describe "#invite_client" do
    it "renders to the client with the accept URL" do
      project = create(:project, clientside_enabled: true)
      inv = create(:invitation, :client, invitable: project, email: "dana@bigco.com")

      mail = InvitationMailer.with(invitation: inv).invite_client

      expect(mail.to).to eq([ "dana@bigco.com" ])
      expect(mail.body.encoded).to include(accept_invitation_url(token: inv.token))
    end

    it "includes the decline link (fourth ruling)" do
      project = create(:project, clientside_enabled: true)
      inv = create(:invitation, :client, invitable: project, email: "dana@bigco.com")

      mail = InvitationMailer.with(invitation: inv).invite_client

      url = decline_invitation_url(token: inv.token)
      # body.encoded concatenates both parts, so a link missing from just one
      # would pass; assert each part on its own.
      expect(mail.text_part.body.to_s).to include(url)
      expect(mail.html_part.body.to_s).to include(url)
    end
  end

  describe "deliverability guard" do
    include ActiveJob::TestHelper

    it "delivers nothing to a blocked address and stamps the invitation (T11)" do
      invitation = create(:invitation)
      create(:invitation_block, inviter: invitation.invited_by, email: invitation.email)

      perform_enqueued_jobs do
        described_class.with(invitation: invitation).invite.deliver_later
      end

      expect(ActionMailer::Base.deliveries).to be_empty
      expect(Invitation.find(invitation.id)).to be_suppressed
      expect(ActivityLog.where(action: "invitation.delivery_suppressed",
                               trackable: invitation).count).to eq(1)
    end

    it "still sends to an unblocked address" do
      invitation = create(:invitation)

      perform_enqueued_jobs do
        described_class.with(invitation: invitation).invite.deliver_later
      end

      expect(ActionMailer::Base.deliveries.size).to eq(1)
    end

    # A suspended invitee cannot act on it (#1132).
    it "delivers nothing to a suspended address" do
      invitation = create(:invitation)
      create(:user, email_address: invitation.email, suspended_at: Time.current)

      perform_enqueued_jobs do
        described_class.with(invitation: invitation).invite.deliver_later
      end

      expect(ActionMailer::Base.deliveries).to be_empty,
        "an invitation reached a suspended address"
    end

    it "does not deliver, stamp, or record for magic links (T12)" do
      invitation = create(:invitation, :magic_link)

      perform_enqueued_jobs do
        described_class.with(invitation: invitation).invite.deliver_later
      end

      expect(ActionMailer::Base.deliveries).to be_empty
      expect(Invitation.find(invitation.id)).not_to be_suppressed
      expect(ActivityLog.where(action: "invitation.delivery_suppressed").count).to eq(0)
    end
  end

  describe "the \"Don't invite me again\" link (#951)" do
    it "puts a signed block-confirmation link in both parts of the invitation mail" do
      invitation = create(:invitation)

      mail = described_class.with(invitation: invitation).invite
      html = mail.html_part.body.decoded
      text = mail.text_part.body.decoded

      # The apostrophe is entity-escaped in the HTML part.
      expect(CGI.unescapeHTML(html)).to include(I18n.t("invitation_mailer.invite.block_action"))
      expect(text).to include("#{I18n.t("invitation_mailer.invite.block_action")}: http")
      url = text[%r{https?://\S+/invitation_block\?token=\S+}]
      expect(url).to be_present
      token = Rack::Utils.parse_query(URI.parse(url).query)["token"]
      expect(Invitation.find_by_token_for(:block_confirmation, token)).to eq(invitation)
    end

    it "puts the same link in the client invitation mail" do
      project = create(:project, clientside_enabled: true)
      client = create(:invitation, :client, invitable: project, email: "dana@bigco.com")

      mail = described_class.with(invitation: client).invite_client

      expect(CGI.unescapeHTML(mail.html_part.body.decoded)).to include(I18n.t("invitation_mailer.invite_client.block_action"))
      expect(mail.text_part.body.decoded).to match(%r{/invitation_block\?token=})
    end
  end
end
