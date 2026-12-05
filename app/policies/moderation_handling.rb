# Who may act on a moderation item: someone it is routed to, acting from inside its community, or an
# operator it fell to because every admin there is part of it. See /docs/developer/moderation.
module ModerationHandling
  # A page asking about many items hands over one Moderation::Routing, so each doesn't read the admins again.
  attr_writer :routing

  def see_who_raised?
    record.raised_by_shown_to?(user)
  end

  # An item's own page, for the admins the queue shows it to: those handling it, and an admin a flag or request
  # is about, who reads it but can't act. Nobody else finds it at all.
  def review?
    return false unless membership&.admin?

    record.handled_by?(user, routing: @routing) || about_them?
  end

  # Learning who wrote an anonymous memory through this item: open, about that memory or its author's own part,
  # handled by them, and not raised by them. AuthorReveal checks it all again under the item's lock.
  def reveal?
    handling_here? && record.raised_by != user && record.respond_to?(:memory_to_reveal) && record.memory_to_reveal.present?
  end

  private

  def handling_here?
    record.open? && record.handled_by?(user, routing: @routing) && (membership.present? || user.operator?)
  end

  def about_them? = false
end
