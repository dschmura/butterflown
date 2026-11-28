module Moderation
  # The audit row is part of the act: if it can't be written, the act rolls back. Trackable's
  # create_activity logs and carries on, which suits the feed, not moderation. See /docs/developer/moderation.
  module Audited
    private

    # in_workspace: nil keeps a row out of every community's log, in the operations feed only.
    def audit!(action, by:, metadata: {}, in_workspace: workspace)
      ActivityLog.create!(actor: by, action: action, trackable: self, workspace: in_workspace, visibility: "admin", metadata: metadata)
    end
  end
end
