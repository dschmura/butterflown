require "rails_helper"

RSpec.describe InvitationBatch do
  def workspace_with_inviter
    membership = create(:membership, :owner)
    [ membership.workspace, membership.user ]
  end

  def batch(workspace, inviter, **attributes)
    InvitationBatch.new(workspace: workspace, invited_by: inviter, **attributes)
  end

  describe "#needs_confirmation?" do
    it "is false when nobody listed was invited or declined" do
      workspace, inviter = workspace_with_inviter

      expect(batch(workspace, inviter, emails: "new@example.com").needs_confirmation?).to be false
    end

    it "is true on a first submission naming an invited address" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, invitable: workspace, email: "invited@example.com", invited_by: inviter)

      expect(batch(workspace, inviter, emails: "invited@example.com, new@example.com").needs_confirmation?).to be true
    end

    it "is false once those addresses are confirmed and unchanged" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, invitable: workspace, email: "invited@example.com", invited_by: inviter)
      confirmed = batch(workspace, inviter, emails: "Invited@example.com, new@example.com",
        existing: "resend", confirmed_emails: [ "invited@example.com" ])

      expect(confirmed.needs_confirmation?).to be false
    end

    it "is true when an invited or declined address was added after confirming" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, invitable: workspace, email: "invited@example.com", invited_by: inviter)
      create(:invitation, :declined, invitable: workspace, email: "declined@example.com", invited_by: inviter)
      changed = batch(workspace, inviter, emails: "invited@example.com, declined@example.com",
        existing: "resend", confirmed_emails: [ "invited@example.com" ])

      expect(changed.needs_confirmation?).to be true
    end
  end

  describe "#resend?" do
    it "is true only for resend" do
      workspace, inviter = workspace_with_inviter

      answers = %w[resend skip anything].map { |existing| batch(workspace, inviter, existing: existing).resend? }

      expect(answers).to eq([ true, false, false ])
    end
  end

  describe "the name and note" do
    it "is valid with a name for one address and a note" do
      workspace, inviter = workspace_with_inviter

      expect(batch(workspace, inviter, emails: "cleo@example.com", invitee_name: "Cleo Hart", note: "Hello")).to be_valid
    end

    it "refuses a name with more than one address" do
      workspace, inviter = workspace_with_inviter
      invitation = batch(workspace, inviter, emails: "cleo@example.com, sam@example.com", invitee_name: "Cleo Hart")

      invitation.validate

      expect(invitation.errors.details[:invitee_name]).to include(error: :one_address)
    end

    it "refuses a name over 100 characters and a note over 1000" do
      workspace, inviter = workspace_with_inviter
      invitation = batch(workspace, inviter, emails: "cleo@example.com", invitee_name: "C" * 101, note: "n" * 1001)

      invitation.validate

      expect(invitation.errors.details).to include(
        invitee_name: [ { error: :too_long, count: 100 } ], note: [ { error: :too_long, count: 1000 } ]
      )
    end

    it "refuses a submission with no address" do
      workspace, inviter = workspace_with_inviter
      invitation = batch(workspace, inviter, emails: " ")

      invitation.validate

      expect(invitation.errors.details[:emails]).to include(error: :blank)
    end
  end

  it "keeps the invite form's field names" do
    expect(InvitationBatch.model_name.param_key).to eq("invitation")
  end
end
