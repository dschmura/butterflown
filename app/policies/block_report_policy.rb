# Reporting is asked of a Block (the blocker's own); resolving, of a BlockReport.
class BlockReportPolicy < ApplicationPolicy
  include ModerationHandling

  def report?
    membership.present? && record.blocker_id == user.id
  end

  def resolve?
    record.respond_to?(:handled_by?) && handling_here?
  end
end
