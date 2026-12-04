# Someone a member blocked in another community, met again here: the member is asked once, privately, whether to
# block them here too. A row is their answer, either way, so they aren't asked again. See /docs/developer/blocks.
class BlockPrompt < ApplicationRecord
  include Tenanted

  belongs_to :user
  belongs_to :blocked, class_name: "User"

  validates :blocked_id, uniqueness: { scope: %i[workspace_id user_id] }

  # Current members here whom the user blocked somewhere, with no block of theirs covering here (so only in other
  # communities) and not yet asked about.
  def self.due_for(user, workspace)
    blocked = Block.where(blocker: user).select(:blocked_id)
    covered = Block.where(blocker: user).covering(workspace).select(:blocked_id)
    asked = where(workspace: workspace, user: user).select(:blocked_id)
    workspace.memberships.kept.where(user_id: blocked).where.not(user_id: covered).where.not(user_id: asked)
      .includes(:user).order(:id)
  end

  # Blocked person id => names of the other communities the user blocked them in.
  def self.blocked_in(user, people, except:)
    Block.where(blocker: user, blocked: people, everywhere: false).where.not(workspace: except).includes(:workspace)
      .group_by(&:blocked_id).transform_values { |blocks| blocks.map { |block| block.workspace.name }.sort }
  end

  # The user's answer about someone due: saved either way, with a block here when it is yes.
  def self.answer!(user:, workspace:, blocked:, block:)
    due_for(user, workspace).find_by!(user: blocked)
    transaction do
      create!(workspace: workspace, user: user, blocked: blocked)
      Block.create!(workspace: workspace, blocker: user, blocked: blocked) if block
    end
  end
end
