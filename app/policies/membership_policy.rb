class MembershipPolicy < ApplicationPolicy
  # Closed to guests, as the People page is.
  def index?
    membership.present? && !membership.guest?
  end

  def update?
    can?("manage_members") && may_grant?(record.role)
  end

  def destroy?
    return false if record.workspace.discarded?

    self_leave? ? may_leave? : can?("manage_members") && may_grant?(record.role)
  end

  # The leave page, for your own place in a community; a community's only owner is shown why they can't yet.
  def leave?
    self_leave? && record.kept? && !personal_workspace? && !record.workspace.discarded?
  end

  def reactivate?
    can?("manage_members") && may_grant?(record.role)
  end

  def transfer_ownership?
    can?("manage_workspace") && record.kept? && !record.owner? && !self_leave?
  end

  def remove_for_cause?
    acting_on_another?(record) && !record.departure_removed_for_cause?
  end

  # An admin can't open their own record.
  def moderation_history?
    can?("manage_members") && record.user_id != user.id
  end

  def clear_memories_for_cause?
    acting_on_another?(record) && record.departure_removed_for_cause?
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

  # Removing for cause and clearing after it: an admin on someone they may grant the role of, never themselves,
  # in a community open to changes.
  def acting_on_another?(record)
    can?("manage_members") && may_grant?(record.role) && !self_leave? && !record.workspace.discarded? && !record.workspace.archived?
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
