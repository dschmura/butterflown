require "rails_helper"

RSpec.describe Invitation, type: :model do
  def named_invitation
    create(:invitation, invitee_name: "Cleo Hart", note: "We met at the planning day.")
  end

  describe "the invitee's name and the sender's note" do
    it "keeps both encrypted at rest" do
      invitation = named_invitation

      raw = Invitation.connection.select_one("SELECT invitee_name, note FROM invitations WHERE id = #{invitation.id}")

      expect(raw.values.join).not_to include("Cleo", "planning")
    end

    it "takes a name up to 100 characters and a note up to 1000" do
      invitation = build(:invitation, invitee_name: "C" * 101, note: "n" * 1001)

      invitation.validate

      expect(invitation.errors.details).to include(
        invitee_name: [ { error: :too_long, count: 100 } ], note: [ { error: :too_long, count: 1000 } ]
      )
    end

    it "lets both go once the invitation is accepted" do
      invitation = named_invitation

      invitation.accept!(create(:user, email_address: invitation.email))

      expect(invitation.reload).to have_attributes(status: "accepted", invitee_name: nil, note: nil)
    end

    it "lets both go once the invitation is declined" do
      invitation = named_invitation

      invitation.decline!

      expect(invitation.reload).to have_attributes(status: "declined", invitee_name: nil, note: nil)
    end

    it "lets both go once the invitation is revoked" do
      invitation = named_invitation

      invitation.revoke!

      expect(invitation.reload).to have_attributes(status: "revoked", invitee_name: nil, note: nil)
    end

    it "keeps both when the invitation is sent again" do
      invitation = named_invitation

      invitation.resend!

      expect(invitation.reload).to have_attributes(invitee_name: "Cleo Hart", note: "We met at the planning day.")
    end
  end
end
