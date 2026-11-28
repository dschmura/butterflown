# Who may act on a moderation item: someone it is routed to, acting from inside its community, or an
# operator it fell to because every admin there is part of it. See /docs/developer/moderation.
module ModerationHandling
  def see_who_raised?
    record.raised_by_shown_to?(user)
  end

  private

  def handling_here?
    record.open? && record.handled_by?(user) && (membership.present? || user.operator?)
  end
end
