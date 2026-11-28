# Who handles a removal request or flag: admins clear of blocks with anyone involved, else blocked
# admins, else, with every admin part of it, the operators. See /docs/developer/moderation.
module Moderation
  def self.admins_for(workspace, involving:)
    involved_ids = involving.compact.map(&:id)
    admins = workspace.memberships.kept.includes(:role, :user).select(&:admin?).map(&:user)
      .reject { |admin| involved_ids.include?(admin.id) }
    clear = admins.reject { |admin| Block.between(admin.id, involved_ids, workspace: workspace).exists? }
    clear.presence || admins
  end

  # Who acts on an item: its admins, or the operators when every admin there is part of it.
  # An operator part of it never handles it either; with every operator part of it, nobody does.
  def self.handlers(workspace, involving:)
    involved_ids = involving.compact.map(&:id)
    admins_for(workspace, involving: involving).presence || operators.reject { |operator| involved_ids.include?(operator.id) }
  end

  def self.operators = User.where(id: Operatorship.kept.select(:user_id)).to_a

  # Every read of a moderation item, its history and its log asks this, so none routes differently.
  def self.routed_to?(user, workspace, involving:) = handlers(workspace, involving: involving).include?(user)

  SIGNAL_AT = 3

  # Person id => how many current members block them, here or everywhere, from three up. Never who.
  def self.blocked_by_counts(workspace)
    members = workspace.memberships.kept.select(:user_id)
    Block.where(blocked_id: members, blocker_id: members)
      .merge(Block.where(workspace: workspace).or(Block.where(everywhere: true)))
      .group(:blocked_id).distinct.count(:blocker_id)
      .select { |_person_id, count| count >= SIGNAL_AT }
  end
end
