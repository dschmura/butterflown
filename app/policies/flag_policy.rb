class FlagPolicy < ApplicationPolicy
  include ModerationHandling

  # The flag has no workspace of its own until saved, so the flagged item's community is checked here.
  # What they hid for themselves still counts: a personal hide never costs them the right to flag.
  def create?
    membership.present? && record.flaggable_known? && record.flagger_id == user.id &&
      record.flagged_memory.workspace_id == Current.workspace.id && record.author_of_flagged != user &&
      (record.flaggable.seen_by?(user) || record.flaggable.class.visible_to(user, counting_hidden_for_me: true).exists?(record.flaggable_id))
  end

  def resolve?
    handling_here?
  end

  alias_method :hide_now?, :resolve?

  # An admin hiding what they came across: a flag in their own name, so another admin decides.
  def hide_directly?
    create? && can?("manage_members")
  end

  private

  def about_them? = record.flagged_author_id == user.id
end
