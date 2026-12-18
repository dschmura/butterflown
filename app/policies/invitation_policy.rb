class InvitationPolicy < ApplicationPolicy
  def index?
    membership.present?
  end

  def create?
    can?("manage_members")
  end

  def destroy? = may_manage_its_role?

  def resend? = may_manage_its_role?

  private

  def may_manage_its_role?
    can?("manage_members") && (record.role.nil? || may_grant?(record.role))
  end
end
