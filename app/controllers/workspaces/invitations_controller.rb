module Workspaces
  class InvitationsController < ApplicationController
    include InvitationSending
    include WorkspaceScoped

    def new
      authorize Invitation
      @invitation = InvitationBatch.new(workspace: @workspace, invited_by: Current.user)
      @roles = assignable_roles_for(Invitation)
    end

    def create
      authorize Invitation

      if invitation_params[:magic_link] == "1"
        create_magic_link
      else
        create_email_invitations
      end
    end

    def destroy
      invitation = @workspace.invitations.find(params[:id])
      authorize invitation
      invitation.revoke!
      redirect_to workspace_members_path(@workspace), notice: t(".revoked")
    end

    private

    def create_email_invitations
      @invitation = InvitationBatch.new(workspace: @workspace, invited_by: Current.user,
                                        **invitation_params.except(:magic_link).to_h.symbolize_keys)
      role = @workspace.effective_roles.find(@invitation.role_id)
      authorize_role_grant!(Invitation, role)
      return refuse_form unless @invitation.valid?
      return confirm_first if @invitation.needs_confirmation?

      choices = @invitation.resend? ? { existing: :resend, declined: :invite } : { existing: :skip, declined: :skip }
      result = Invitation.bulk_invite!(workspace: @workspace, emails: @invitation.emails, role: role, invited_by: Current.user,
                                       invitee_name: @invitation.invitee_name, note: @invitation.note,
                                       may_resend: ->(row) { policy(row).resend? }, **choices)

      notice = t("workspaces.invitations.create.sent", count: result[:sent])
      notice += " " + t("workspaces.invitations.create.not_sent", count: result[:skipped]) if result[:skipped].positive?
      result[:limited].each do |email|
        notice += " " + t("workspaces.invitations.create.limited", email: email, count: Invitation.recipient_daily_limit)
      end
      # The cap is never applied silently: a sender who pasted more addresses than we will take is told (D13).
      notice += " " + t("workspaces.invitations.create.capped", cap: Invitation::MAX_EMAILS_PER_SUBMISSION) if result[:over_limit]

      redirect_to workspace_members_path(@workspace), notice: notice
    end

    def refuse_form
      @roles = assignable_roles_for(Invitation)
      render :new, status: :unprocessable_content
    end

    def confirm_first
      ActiveRecord::Associations::Preloader.new(records: @invitation.already_invited, associations: :role).call
      @send_again, @cannot_send_again = @invitation.already_invited.partition { |row| policy(row).resend? }
      @new_address_count = @invitation.new_addresses.size
      @roles = assignable_roles_for(Invitation)
      render :new, status: :unprocessable_content
    end

    def create_magic_link
      role = @workspace.effective_roles.find(invitation_params[:role_id])
      authorize_role_grant!(Invitation, role)
      invitation = @workspace.invitations.create!(
        role: role,
        invited_by: Current.user
      )

      redirect_to workspace_members_path(@workspace),
        notice: t("workspaces.invitations.create.magic_link_created"),
        flash: { magic_link_url: accept_invitation_url(token: invitation.token) }
    end

    def invitation_params
      params.require(:invitation).permit(:emails, :role_id, :magic_link, :existing, :invitee_name, :note, confirmed_emails: [])
    end
  end
end
