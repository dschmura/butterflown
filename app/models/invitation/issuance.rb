class Invitation < ApplicationRecord
  # Issuing an invitation: the single-create paths, the bulk form's
  # parsing and cap, and the duplicate rule they all share.
  module Issuance
    extend ActiveSupport::Concern

    MAX_EMAILS_PER_SUBMISSION = 20

    ParsedEmailList = Data.define(:emails, :over_limit) do
      def over_limit? = over_limit
      def empty? = emails.empty?
    end

    class_methods do
      def recipient_daily_limit = Rails.configuration.x.invitations.recipient_daily_limit

      def count_recipient_send!(email:, workspace:)
        raise RecipientLimitReached unless EmailRecipientThrottle.allow!(email, kind: :invitation, workspace: workspace)

        true
      end

      # `pending`, not `acceptable`: narrowing it reopens a blocked-vs-unblocked oracle (invariant I3).
      # See /docs/developer/security (Invitation blocks).
      def already_invited?(invitable:, email:, invited_by:)
        existing = invitable.invitations.pending.where(email: normalize_value_for(:email, email))
        existing.unsuppressed.exists? || existing.where(invited_by: invited_by).exists?
      end

      def invite_client!(project:, email:, invited_by:)
        # The same signal the `pending_live` index raises, so the pre-check and a
        # lost race land on the controller's one rescue and one flash.
        raise ActiveRecord::RecordNotUnique, "pending invitation already exists" if
          already_invited?(invitable: project, email: email, invited_by: invited_by)

        invitation = new(invitable: project, email: email, client: true, invited_by: invited_by)
        invitation.validate!
        count_recipient_send!(email: invitation.email, workspace: project.workspace)
        invitation.save!
        InvitationMailer.with(invitation: invitation).invite_client.deliver_later
        invitation
      end

      def parse_email_list(emails)
        all = Array(emails).flat_map { |chunk| chunk.to_s.split(/[\n,]/) }.map(&:strip).reject(&:blank?)

        ParsedEmailList.new(
          emails: all.first(MAX_EMAILS_PER_SUBMISSION),
          over_limit: all.size > MAX_EMAILS_PER_SUBMISSION
        )
      end

      # Pending rows a send-again acts on, one per address: live, else the sender's own ghost, else the newest ghost.
      def already_invited_in(workspace:, emails:, invited_by:)
        rows = workspace.invitations.pending.where(email: emails).order(created_at: :desc, id: :desc).to_a
        rows.group_by(&:email).map do |_email, candidates|
          candidates.find { |row| !row.suppressed? } ||
            candidates.find { |row| row.invited_by_id == invited_by.id } ||
            candidates.first
        end
      end

      # Reads invitation statuses only, never InvitationBlock: a declined-and-blocked address reads as a plain decline (I3).
      def declined_in(workspace:, emails:)
        history = workspace.invitations.where(email: emails).order(:created_at, :id).pluck(:email, :status)
        history.group_by(&:first).filter_map do |email, rows|
          statuses = rows.map(&:last)
          email if statuses.exclude?("pending") && statuses.last == "declined"
        end
      end

      # `sent` counts invitation emails attempted; delivery is asynchronous and may be suppressed.
      # A name and note go on each new invitation; sending one again keeps what it was first sent with.
      def bulk_invite!(workspace:, emails:, role:, invited_by:, existing: :skip, declined: :invite, may_resend: nil,
                       invitee_name: nil, note: nil)
        raise ArgumentError, "existing: :resend needs may_resend:" if existing == :resend && may_resend.nil?

        parsed = parse_email_list(emails)
        addresses = parsed.emails.map { |email| normalize_value_for(:email, email) }
        members = workspace.memberships.kept.joins(:user).pluck(:email_address).to_set
        invited = already_invited_in(workspace: workspace, emails: addresses, invited_by: invited_by).index_by(&:email)
        declined_addresses = declined == :skip ? declined_in(workspace: workspace, emails: addresses).to_set : Set.new
        blocked = InvitationBlock.where(inviter: invited_by, email: addresses).pluck(:email).to_set
        details = { invitee_name: invitee_name.presence, note: note.presence }
        handled = Set.new
        outcome = { sent: 0, skipped: 0, limited: [] }

        addresses.each do |email|
          result =
            if !email.to_s.match?(User::EMAIL_FORMAT) || members.include?(email) || !handled.add?(email) then :skipped
            elsif invited[email]
              existing == :resend ? send_again_to(workspace, invited[email], invited_by:, may_resend:, blocked:, details:) : :skipped
            elsif declined_addresses.include?(email) then :skipped
            else invite_counted(workspace, email, role_id: role.id, invited_by:, blocked: blocked.include?(email), details:)
            end
          result == :limited ? outcome[:limited] << email : outcome[result] += 1
        end

        outcome.merge(over_limit: parsed.over_limit?)
      end

      private

      # Live row or the sender's own ghost: rotate it. Another inviter's ghost: a new invitation, keeping its role.
      def send_again_to(workspace, chosen, invited_by:, may_resend:, blocked:, details:)
        row = workspace.invitations.find(chosen.id)
        return :skipped unless may_resend.call(row)
        return send_again(row) if !row.suppressed? || row.invited_by_id == invited_by.id

        invite_counted(workspace, row.email, role_id: row.role_id, invited_by:, blocked: blocked.include?(row.email), details:)
      end

      # RecordInvalid is while_still_pending!'s refusal: the row was accepted, declined or revoked since it was read.
      def send_again(row)
        row.resend_and_deliver!
        :sent
      rescue ActiveRecord::RecordInvalid
        :skipped
      rescue RecipientLimitReached
        :limited
      end

      def invite_counted(workspace, email, role_id:, invited_by:, blocked:, details: {})
        count_recipient_send!(email: email, workspace: workspace)
        invitation = workspace.invitations.create!(
          email: email, role_id: role_id, invited_by: invited_by, suppressed_at: (Time.current if blocked), **details
        )
        InvitationMailer.with(invitation: invitation).invite.deliver_later
        :sent
      rescue RecipientLimitReached
        :limited
      rescue ActiveRecord::RecordNotUnique
        # Both collision shapes count `skipped`: neither created a record, and counting a ghost as
        # sent is the blocked-address oracle. See /docs/developer/security (Invitation blocks).
        :skipped
      end
    end
  end
end
