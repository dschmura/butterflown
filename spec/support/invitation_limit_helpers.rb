# Spends an address's whole invitation budget in one workspace. Count in memory first (RateLimitCounting).
module InvitationLimitHelpers
  def use_up_invitation_limit(email, workspace)
    Invitation.recipient_daily_limit.times { EmailRecipientThrottle.allow!(email, kind: :invitation, workspace: workspace) }
  end
end

RSpec.configure do |config|
  config.include InvitationLimitHelpers
end
