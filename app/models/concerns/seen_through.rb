# A record read through visible_to for one viewer remembers it while the object lives, so a page's policies skip
# asking again; one found any other way, as when an action runs, is checked in full. See /docs/developer/screens.
module SeenThrough
  def seen_by!(user)
    @seen_by_id = user&.id
    self
  end

  def seen_by?(user) = user.present? && @seen_by_id == user.id

  # While the page reads it for that viewer, a question about it is asked once; otherwise every time.
  def answer_once(key)
    return yield unless @seen_by_id

    @answers ||= {}
    @answers.fetch(key) { @answers[key] = yield }
  end
end
