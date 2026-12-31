# frozen_string_literal: true

# Warns a workspace's owners once it holds 80% of the members or the storage it may, at most once a day for each.
# Projects are left out on purpose. See /docs/developer/background-jobs.
class WorkspaceCapacitySweepJob < ApplicationJob
  queue_as :default

  THRESHOLD = 0.8

  def perform
    Workspace.kept.find_each do |workspace|
      sweep_members_metric(workspace)
      sweep_storage_metric(workspace)
    end
  end

  private

  def sweep_members_metric(workspace)
    limit = workspace.max_members
    return unless limit

    current = workspace.memberships.kept.count
    warn_owners(workspace, "members", current, limit) if current >= limit * THRESHOLD
  end

  # Written out as sizes here, since the notification and its email print these as they are.
  def sweep_storage_metric(workspace)
    limit = workspace.storage_limit
    return unless limit

    used = workspace.storage_used
    warn_owners(workspace, "storage", *[ used, limit ].map { ActiveSupport::NumberHelper.number_to_human_size(it) }) if used >= limit * THRESHOLD
  end

  # Delivered to nobody by name: the notifier finds the owners.
  def warn_owners(workspace, metric, current, limit)
    WorkspaceCapacityApproachingNotifier.with(record: workspace, metric:, current:, limit:).deliver(nil)
  end
end
