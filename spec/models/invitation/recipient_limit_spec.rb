require "rails_helper"

# Invitation::Issuance's send-again and limit examples; scoped by directory to the trait.
RSpec.describe Invitation, type: :model do
  def workspace_with_inviter
    workspace = create(:workspace)
    inviter = create(:user)
    create(:membership, :owner, user: inviter, workspace: workspace)
    count_rate_limits_in_memory
    [ workspace, inviter ]
  end

  def member_role = Role.system_default!("member")

  def admin_role = Role.system_default!("admin")

  def ghost(workspace, email, invited_by:, role: member_role)
    create(:invitation, :suppressed, invitable: workspace, email: email, invited_by: invited_by, role: role)
  end

  def bulk_invite(workspace, inviter, emails, **options)
    Invitation.bulk_invite!(workspace: workspace, emails: emails, role: member_role, invited_by: inviter, **options)
  end

  def send_again(workspace, inviter, emails, may_resend: ->(_row) { true }, **options)
    bulk_invite(workspace, inviter, emails, existing: :resend, may_resend: may_resend, **options)
  end

  def use_up_limit(email, workspace)
    3.times { EmailRecipientThrottle.allow!(email, kind: :invitation, workspace: workspace) }
  end

  def sends_left(email, workspace)
    Array.new(3) { EmailRecipientThrottle.allow!(email, kind: :invitation, workspace: workspace) }.count(true)
  end

  describe ".already_invited_in" do
    it "finds the row to act on" do
      workspace, inviter = workspace_with_inviter
      other = create(:user)
      live = create(:invitation, invitable: workspace, email: "live@example.com", invited_by: other)
      ghost(workspace, "live@example.com", invited_by: inviter)
      own = ghost(workspace, "own@example.com", invited_by: inviter)
      ghost(workspace, "own@example.com", invited_by: other)
      ghost(workspace, "other@example.com", invited_by: other)
      newest = ghost(workspace, "other@example.com", invited_by: create(:user))
      expired = create(:invitation, :expired, invitable: workspace, email: "expired@example.com", invited_by: other)
      create(:invitation, :accepted, invitable: workspace, email: "accepted@example.com", invited_by: other)
      create(:invitation, :revoked, invitable: workspace, email: "revoked@example.com", invited_by: other)
      add_member(workspace, user: create(:user, email_address: "member@example.com"))
      emails = %w[live own other expired accepted revoked member].map { |name| "#{name}@example.com" }

      found = Invitation.already_invited_in(workspace: workspace, emails: emails, invited_by: inviter)

      expect(found).to contain_exactly(live, own, newest, expired)
    end
  end

  describe ".declined_in" do
    it "lists who declined" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, :declined, invitable: workspace, email: "declined@example.com", invited_by: inviter)
      create(:invitation, :declined, invitable: workspace, email: "blocked@example.com", invited_by: inviter)
      create(:invitation_block, inviter: inviter, email: "blocked@example.com")
      create(:invitation, :declined, invitable: workspace, email: "again@example.com", invited_by: inviter)
      create(:invitation, invitable: workspace, email: "again@example.com", invited_by: inviter)
      create(:invitation, :declined, invitable: workspace, email: "withdrawn@example.com", invited_by: inviter)
      create(:invitation, :revoked, invitable: workspace, email: "withdrawn@example.com", invited_by: inviter)
      create(:invitation, :revoked, invitable: workspace, email: "revoked@example.com", invited_by: inviter)
      emails = %w[declined blocked again withdrawn revoked].map { |name| "#{name}@example.com" }

      declined = Invitation.declined_in(workspace: workspace, emails: emails)

      expect(declined).to contain_exactly("declined@example.com", "blocked@example.com")
    end
  end

  describe ".bulk_invite!" do
    it "sends again to a live row" do
      workspace, inviter = workspace_with_inviter
      invitation = create(:invitation, invitable: workspace, email: "live@example.com", invited_by: inviter,
        role: admin_role, expires_at: 1.day.from_now)
      token = invitation.token

      result = nil
      expect { result = send_again(workspace, inviter, "live@example.com") }
        .to have_enqueued_mail(InvitationMailer, :invite)

      expect(result).to eq(sent: 1, skipped: 0, limited: [], over_limit: false)
      invitation.reload
      expect(invitation.expires_at).to be_within(1.minute).of(Invitation::LIFETIME.from_now)
      expect(invitation.token).not_to eq(token)
      expect(invitation.role).to eq(admin_role)
      expect(workspace.invitations.where(email: "live@example.com").count).to eq(1)
    end

    it "sends again to the sender's own ghost the same way" do
      workspace, inviter = workspace_with_inviter
      invitation = ghost(workspace, "own@example.com", invited_by: inviter)
      create(:invitation_block, inviter: inviter, email: "own@example.com")
      token = invitation.token

      result = send_again(workspace, inviter, "own@example.com")

      expect(result).to eq(sent: 1, skipped: 0, limited: [], over_limit: false)
      expect(invitation.reload.token).not_to eq(token)
      expect(workspace.invitations.where(email: "own@example.com").count).to eq(1)
    end

    it "gives another inviter's ghost a new invitation from this sender with the ghost's role" do
      workspace, inviter = workspace_with_inviter
      ghost(workspace, "theirs@example.com", invited_by: create(:user), role: admin_role)

      result = send_again(workspace, inviter, "theirs@example.com")

      expect(result).to eq(sent: 1, skipped: 0, limited: [], over_limit: false)
      created = workspace.invitations.find_by!(email: "theirs@example.com", invited_by: inviter)
      expect(created.role).to eq(admin_role)
      expect(created).not_to be_suppressed
    end

    it "skips what the sender may not resend, live or another inviter's ghost" do
      workspace, inviter = workspace_with_inviter
      other = create(:user)
      live = create(:invitation, invitable: workspace, email: "live@example.com", invited_by: other)
      theirs = ghost(workspace, "theirs@example.com", invited_by: other)
      tokens = [ live.token, theirs.token ]

      result = send_again(workspace, inviter, "live@example.com, theirs@example.com", may_resend: ->(_row) { false })

      expect(result).to eq(sent: 0, skipped: 2, limited: [], over_limit: false)
      expect([ live.reload.token, theirs.reload.token ]).to eq(tokens)
      expect(workspace.invitations.count).to eq(2)
      expect([ sends_left("live@example.com", workspace), sends_left("theirs@example.com", workspace) ]).to eq([ 3, 3 ])
    end

    it "skips a row that stopped being pending, spends nothing on it, and still sends the rest" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, invitable: workspace, email: "gone@example.com", invited_by: inviter)
      accept_as_checked = ->(row) { row.update_columns(status: "accepted", accepted_at: Time.current) }

      result = send_again(workspace, inviter, "gone@example.com, new@example.com", may_resend: accept_as_checked)

      expect(result).to eq(sent: 1, skipped: 1, limited: [], over_limit: false)
      expect(workspace.invitations.pending.pluck(:email)).to eq([ "new@example.com" ])
      expect(sends_left("gone@example.com", workspace)).to eq(3)
    end

    it "sends once to a new address however often it is listed" do
      workspace, inviter = workspace_with_inviter

      result = bulk_invite(workspace, inviter, "new@example.com, NEW@example.com")

      expect(result[:sent]).to eq(1)
      expect(workspace.invitations.count).to eq(1)
      expect(sends_left("new@example.com", workspace)).to eq(2)
    end

    it "sends again once however often an invited address is listed" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, invitable: workspace, email: "live@example.com", invited_by: inviter)

      result = send_again(workspace, inviter, "live@example.com\nLive@Example.com")

      expect(result[:sent]).to eq(1)
      expect(sends_left("live@example.com", workspace)).to eq(2)
    end

    it "refuses past the limit, live or ghost, and keeps the links" do
      workspace, inviter = workspace_with_inviter
      live = create(:invitation, invitable: workspace, email: "live@example.com", invited_by: inviter)
      own = ghost(workspace, "own@example.com", invited_by: inviter)
      %w[live@example.com own@example.com].each { |email| use_up_limit(email, workspace) }
      tokens = [ live.token, own.token ]

      result = send_again(workspace, inviter, "live@example.com, own@example.com")

      expect(result).to eq(sent: 0, skipped: 0, limited: %w[live@example.com own@example.com], over_limit: false)
      expect([ live.reload.token, own.reload.token ]).to eq(tokens)
    end

    it "leaves out people who declined when asked" do
      workspace, inviter = workspace_with_inviter
      create(:invitation, :declined, invitable: workspace, email: "declined@example.com", invited_by: inviter)

      result = bulk_invite(workspace, inviter, "declined@example.com", declined: :skip)

      expect(result).to eq(sent: 0, skipped: 1, limited: [], over_limit: false)
      expect(workspace.invitations.pending).to be_empty
    end

    it "requires the resend check" do
      workspace, inviter = workspace_with_inviter

      expect { bulk_invite(workspace, inviter, "live@example.com", existing: :resend) }.to raise_error(ArgumentError)
    end

    it "skips an invited address by default, whoever's ghost it is" do
      workspace, inviter = workspace_with_inviter
      live = create(:invitation, invitable: workspace, email: "live@example.com", invited_by: inviter)
      ghost(workspace, "theirs@example.com", invited_by: create(:user))
      token = live.token

      result = bulk_invite(workspace, inviter, "live@example.com, theirs@example.com")

      expect(result).to eq(sent: 0, skipped: 2, limited: [], over_limit: false)
      expect(live.reload.token).to eq(token)
      expect(workspace.invitations.count).to eq(2)
    end
  end
end
