# Turns pending mentions unnamed once their 14 days are up. See /docs/developer/mentions.
class MentionLapseSweepJob < ApplicationJob
  queue_as :low

  def perform
    Mention.lapse_overdue
  end
end
