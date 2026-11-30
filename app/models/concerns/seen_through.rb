# A record read through visible_to for one viewer remembers it while the object lives, so a page's policies skip
# asking again; one found any other way, as when an action runs, is checked in full. See /docs/developer/screens.
module SeenThrough
  def seen_by!(user)
    @seen_by_id = user&.id
    self
  end

  def seen_by?(user) = user.present? && @seen_by_id == user.id
end
