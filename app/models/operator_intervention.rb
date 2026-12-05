# An operator stepping in short of suspending a community: appointing a member as admin or owner, then
# removing an abusing admin, in that order so the owner floor holds. See /docs/developer/moderation.
class OperatorIntervention < ApplicationRecord
  include Tenanted
  include Moderation::Audited

  APPOINTED_AS = %w[admin owner].freeze
  REMOVALS = %w[removed removed_for_cause].freeze
  RANK = { "admin" => 1, "owner" => 2 }.freeze

  class NotRemoved < StandardError; end

  belongs_to :operator, class_name: "User"
  belongs_to :appointed, class_name: "User"
  belongs_to :removed, class_name: "User"

  # The reason is the operators' alone: it may name the anonymous case behind the intervention.
  encrypts :reason

  attr_accessor :appointed_membership, :removed_membership

  validates :reason, presence: true
  validates :appointed_as, inclusion: { in: APPOINTED_AS }
  validates :removal, inclusion: { in: REMOVALS }
  validate :by_a_current_operator, :by_an_outsider, :appointing_a_member_here, :raising_the_appointee,
    :removing_an_admin_here, on: :create

  # Raises Membership::LastOwner, changing nothing, when the removal would leave the community without an owner.
  def self.carry_out!(operator:, appoint:, as:, remove:, removal:, reason:)
    intervention = new(workspace: remove.workspace, operator: operator, appointed: appoint.user, removed: remove.user,
      appointed_as: as, removal: removal, reason: reason, appointed_membership: appoint, removed_membership: remove)

    # Validated on both memberships as they stand under the workspace's lock, not as the caller read them.
    transaction do
      remove.workspace.lock!
      [ appoint, remove ].each(&:reload)
      intervention.save!
      intervention.send(:step_in!)
    end
    intervention
  end

  # Routed to every admin of the community: it concerns no member's anonymity.
  def involved = []

  def involved_ids(routing: nil) = []

  private

  def step_in!
    appointed_membership.change_role!(Role.system_default!(appointed_as))
    if removal == "removed_for_cause"
      # The admins' own removal row carries this, never the reason, which stays on the intervention.
      removed_membership.remove_for_cause!(by: operator, reason: I18n.t("operator_interventions.removal_reason"))
    else
      removed_membership.deactivate!(removed_by: operator)
    end
    raise NotRemoved unless removed_membership.reload.discarded?

    audit!("operator_intervention.created", by: operator,
      metadata: { "appointed_id" => appointed_id, "as" => appointed_as, "removed_id" => removed_id, "removal" => removal })
  end

  def by_a_current_operator
    errors.add(:operator, :not_an_operator) unless operator&.operator?
  end

  # An operator with a place in the community can't step into its roles: that would be self-dealing.
  def by_an_outsider
    errors.add(:operator, :a_member_here) if workspace && workspace.memberships.kept.exists?(user_id: operator_id)
  end

  def raising_the_appointee
    current = if appointed_membership&.owner? then RANK["owner"] elsif appointed_membership&.admin? then RANK["admin"] else 0 end
    errors.add(:appointed_as, :not_a_promotion) unless RANK.fetch(appointed_as, 0) > current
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
