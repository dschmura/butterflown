# Passes author-route removal requests the author left unanswered past their 3 days to the admins.
# See /docs/developer/moderation.
class RemovalRequestEscalationJob < ApplicationJob
  queue_as :low

  def perform
    RemovalRequest.overdue.where(recipients: "author").find_each(&:escalate_overdue!)
  end
end
