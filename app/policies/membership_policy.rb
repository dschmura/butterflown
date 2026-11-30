class MembershipPolicy < ApplicationPolicy
  def index?
    membership.present?
  end

  def update?
    can?("manage_members") && may_grant?(record.role)
  end

  def destroy?
    return false if record.workspace.discarded?

    self_leave? ? may_leave? : can?("manage_members")
  end

  def reactivate?
    can?("manage_members") && may_grant?(record.role)
  end

  def transfer_ownership?
    can?("manage_workspace")
  end

  def remove_for_cause?
    can?("manage_members") && may_grant?(record.role) && !record.departure_removed_for_cause? && !self_leave? &&
      !record.workspace.discarded?
  end

  # An admin can't open their own record.
  def moderation_history?
    can?("manage_members") && record.user_id != user.id
  end

  def clear_memories_for_cause?
    can?("manage_members") && record.departure_removed_for_cause?
  end

  def change_preset?
    can?("manage_members") && record.kept? && record.governed_by_preset?
  end

  # Only the member themselves takes their joining steps.
  def join?
    record.kept? && record.user_id == user.id
  end

  private

  def self_leave?
    record.user == user
  end

  def may_leave?
    !personal_workspace? && !sole_owner?
  end

  def personal_workspace?
    record.workspace.id == user.personal_workspace_id
  end

  # One indexed EXISTS, fired only for owner rows — cheaper and fresher than
  # materializing the full owner roster.
  def sole_owner?
    record.owner? && !Membership.other_kept_owners(record.workspace_id, excluding: record.id).exists?
  end
end
