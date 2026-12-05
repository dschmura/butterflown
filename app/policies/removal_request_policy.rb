class RemovalRequestPolicy < ApplicationPolicy
  include ModerationHandling

  # The request has no workspace of its own until saved, so the resource's community is checked here.
  # What they hid for themselves still counts: a personal hide never costs them the right to ask.
  def create?
    membership.present? && record.memory_resource.present? && record.memory_resource.memory.workspace_id == Current.workspace.id &&
      record.requester_id == user.id && record.memory_resource.contributor_id != user.id &&
      (record.memory_resource.seen_by?(user) || MemoryResource.visible_to(user, counting_hidden_for_me: true).exists?(record.memory_resource_id))
  end

  # The page of one request: the person who made it, and the author while it is theirs to answer. Never anyone
  # else, so who asked stays between the requester and whoever handles it.
  def show?
    return false unless membership.present?

    record.requester_id == user.id || told_the_author?
  end

  # Admins answer whenever a request reaches them; the author answers one sent only to them.
  # The relayed anonymous author answers only while their answer is awaited; the outcome stays the admins'.
  def decide?
    return true if answering_the_relay?
    return handling_here? if record.answered_by_admins?

    membership.present? && record.open? && record.resource_author_id == user.id
  end

  def hide_now?
    handling_here?
  end

  # The requester's step alone, after the author's "kept" or 3 days of silence.
  def escalate?
    membership.present? && record.requester_id == user.id && record.escalatable?
  end

  # What the author said before it reached the admins is for the admins handling it.
  def see_author_history?
    record.answered_by_admins? && record.handled_by?(user)
  end

  def relay?
    hide_now? && record.anonymous_author? && record.relayed_at.nil?
  end

  private

  def about_them? = record.answered_by_admins? && record.resource_author_id == user.id

  def answering_the_relay? =membership.present? && record.awaiting_relayed_answer? && record.resource_author_id == user.id

  # The author it was sent to, or the anonymous author an admin relayed it to, who reads it but doesn't decide it.
  def told_the_author?
    record.resource_author_id == user.id && (record.to_author? ? record.reaches_author? : record.relayed_at.present?)
  end
end
