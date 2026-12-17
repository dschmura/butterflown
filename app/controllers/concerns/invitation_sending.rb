# frozen_string_literal: true

# Every surface that sends an invitation: a verified sender, and one submission limit. See /docs/developer/security.
module InvitationSending
  extend ActiveSupport::Concern

  included do
    before_action :require_verified_sender!, only: :create
    rate_limit to: 10, within: 3.minutes, scope: "invitation-sending", only: :create,
      by: -> { Current.user&.id || request.remote_ip },
      with: -> { redirect_back fallback_location: root_path, alert: t("invitations.rate_limited") }
  end

  private

  def require_verified_sender!
    return if Current.user&.can_invite?

    respond_to do |format|
      format.any(:html, :turbo_stream) do
        redirect_back fallback_location: root_path, alert: t("invitations.unverified_sender")
      end
    end
  end
end
