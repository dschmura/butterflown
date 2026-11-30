# Whether the signed-in member is still taking a community's joining steps, so nothing in it is theirs yet.
# Raises on a nil community, so a controller that reaches it without one fails loudly. See /docs/developer/joining.
module JoiningGate
  def self.unfinished?(workspace, user)
    raise ArgumentError, "the joining gate needs a community" if workspace.nil?

    workspace.memberships.kept.where(user: user).where.not(joining_step: nil).exists?
  end

  private

  def joining_unfinished_in?(workspace)
    JoiningGate.unfinished?(workspace, Current.user)
  end
end
