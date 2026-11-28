# An operator stepping in short of suspending a community: appointing a member as admin or owner, then
# removing an abusing admin, in that order so the owner floor holds. See /docs/developer/moderation.
class OperatorIntervention < ApplicationRecord
  include Tenanted
  include Moderation::Audited

  APPOINTED_AS = %w[admin owner].freeze
  REMOVALS = %w[removed removed_for_cause].freeze

  belongs_to :operator, class_name: "User"
  belongs_to :appointed, class_name: "User"
  belongs_to :removed, class_name: "User"

  # The reason is the operators' alone: it may name the anonymous case behind the intervention.
  encrypts :reason

  attr_accessor :appointed_membership, :removed_membership

  validates :reason, presence: true
  validates :appointed_as, inclusion: { in: APPOINTED_AS }
  validates :removal, inclusion: { in: REMOVALS }
  validate :by_a_current_operator, :appointing_a_member_here, :removing_an_admin_here, on: :create

  # Raises Membership::LastOwner, changing nothing, when the removal would leave the community without an owner.
  def self.carry_out!(operator:, appoint:, as:, remove:, removal:, reason:)
    intervention = new(workspace: remove.workspace, operator: operator, appointed: appoint.user, removed: remove.user,
      appointed_as: as, removal: removal, reason: reason, appointed_membership: appoint, removed_membership: remove)

    transaction do
      intervention.save!
      intervention.send(:step_in!)
    end
    intervention
  end

  # Routed to every admin of the community: it concerns no member's anonymity.
  def involved = []

  private

  def step_in!
    appointed_membership.change_role!(Role.system_default!(appointed_as))
    if removal == "removed_for_cause"
      # The admins' own removal row carries this, never the reason, which stays on the intervention.
      removed_membership.remove_for_cause!(by: operator, reason: I18n.t("operator_interventions.removal_reason"))
    else
      removed_membership.deactivate!(removed_by: operator)
    end
    audit!("operator_intervention.created", by: operator,
      metadata: { "appointed_id" => appointed_id, "as" => appointed_as, "removed_id" => removed_id, "removal" => removal })
  end

  def by_a_current_operator
    errors.add(:operator, :not_an_operator) unless operator&.operator?
  end

  def appointing_a_member_here
    member = appointed_membership
    return if member&.kept? && member.workspace_id == workspace_id && member != removed_membership

    errors.add(:appointed, :not_a_member_here)
  end

  def removing_an_admin_here
    errors.add(:removed, :not_an_admin_here) unless removed_membership&.kept? && removed_membership.admin?
  end
end
