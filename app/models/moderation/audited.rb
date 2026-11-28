module Moderation
  # The audit row is part of the act: if it can't be written, the act rolls back. Trackable's
  # create_activity logs and carries on, which suits the feed, not moderation. See /docs/developer/moderation.
  module Audited
    private

    def audit!(action, by:, metadata: {})
      ActivityLog.create!(actor: by, action: action, trackable: self, workspace: workspace, visibility: "admin", metadata: metadata)
    end
  end
end
