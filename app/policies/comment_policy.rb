# Who may comment under a memory or a reflection, change their words, or take a comment down.
# See /docs/developer/comments.
class CommentPolicy < ApplicationPolicy
  def create?
    return false unless user && record.author_id == user.id && in_the_memorys_community?
    return false unless membership&.may_comment? && visible?
    return false if memory.comment_rule == "author" && !authored?
    return false if held?
    return false unless memory.workspace.accepts_new_memories?

    !blocked_by_the_writer?
  end

  # Not while moderation holds the memory, as for the memory itself; taking it down still settles it.
  def update?
    acting_here? && record.author_id == user.id && memory.workspace.accepts_new_memories? && !held?
  end

  # Its writer, the memory's author, or the writer of the reflection it is under: each keeps their own space.
  def destroy?
    acting_here? && (record.author_id == user.id || authored? || writes_the_reflection?) && memory.workspace.accepts_new_memories?
  end

  # The page that changes a comment, or takes it down: whoever may do either.
  def edit? = update? || destroy?

  private

  def memory = record.target_memory

  def visible?
    record.commentable.seen_by?(user) || record.commentable.class.visible_to(user).exists?(record.commentable_id)
  end

  def authored? = memory&.author_id == user&.id

  def writes_the_reflection? = record.on_reflection? && record.commentable.contributor_id == user.id

  # "B can't comment on A's": a reflection's writer blocking them closes it to them, as a memory's author does.
  def blocked_by_the_writer?
    return false unless record.on_reflection?

    blocking = memory.answer_once([ :blocking, user.id ]) do
      Block.where(blocked: user).merge(Block.where(workspace_id: memory.workspace_id).or(Block.where(everywhere: true))).pluck(:blocker_id).to_set
    end
    blocking.include?(record.commentable.contributor_id)
  end

  # Moderation holds the whole memory: nothing is added or changed under it. Asked once per page.
  def held? = memory.answer_once(:held) { Flag.holding(memory).exists? }

  def acting_here? = user.present? && in_the_memorys_community? && membership.present?

  # A comment carries no workspace_id, so ApplicationPolicy's cross-workspace guard can't see it.
  def in_the_memorys_community? = memory.present? && memory.workspace_id == Current.workspace&.id
end
