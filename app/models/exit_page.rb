# A former member's own page for a community they left or were removed from: their memories and their reflections
# there, to download or delete for 90 days. Only a community that is still open has one. See /docs/developer/leaving.
class ExitPage
  attr_reader :membership

  def self.all_for(user, now: Time.current)
    Membership.discarded.where(user: user).where.not(departure: nil)
      .where("memberships.discarded_at > ?", now - Memory::LeftBehind::HELD_FOR)
      .joins(:workspace).merge(Workspace.kept.not_suspended)
      .includes(:workspace).order(discarded_at: :desc, id: :desc)
      .map { |membership| new(membership, now: now) }
  end

  # Another person's page, a community they're still in, or one past its 90 days: not found, as one that never was.
  def self.find(user, slug, now: Time.current)
    all_for(user, now: now).find { |page| page.workspace.slug == slug.to_s } || raise(ActiveRecord::RecordNotFound)
  end

  def initialize(membership, now: Time.current)
    @membership = membership
    @now = now
  end

  def workspace = membership.workspace

  def user = membership.user

  def ends_on = (membership.discarded_at + Memory::LeftBehind::HELD_FOR).to_date

  def days_left = [ (ends_on - @now.to_date).to_i, 0 ].max

  # Removed for cause, they keep a copy but only the admins delete (MemoryPolicy#destroy?); an archived community is
  # read-only for everyone, so its page is for downloading.
  def deleting_allowed? = !membership.departure_removed_for_cause? && !workspace.archived?

  def removed_for_cause? = membership.departure_removed_for_cause?

  def memories
    @memories ||= Memory.on_exit_page_of(user, now: @now).where(workspace: workspace).order(created_at: :desc, id: :desc).to_a
  end

  def reflections
    @reflections ||= MemoryResource.on_exit_page_of(user, now: @now).joins(:memory).where(memories: { workspace_id: workspace.id })
      .order(created_at: :desc, id: :desc).to_a
  end

  # One of theirs by id, read on its own for deleting; anything else is not found.
  def memory(id) = Memory.on_exit_page_of(user, now: @now).where(workspace: workspace).find(id)

  def reflection(id) = MemoryResource.on_exit_page_of(user, now: @now).joins(:memory).where(memories: { workspace_id: workspace.id }).find(id)

  # Only the parts they made on a memory: on their own, someone else's reflection stays with its writer; beside their
  # reflection on someone else's, the photos they added, which go with it when it's deleted.
  def parts_on(memory_id) = parts_by_memory.fetch(memory_id, [])

  def empty? = memories.empty? && reflections.empty?

  private

  def parts_by_memory
    @parts_by_memory ||= MemoryResource.where(memory_id: memories.map(&:id) + reflections.map(&:memory_id), contributor_id: user.id)
      .includes(:rich_text_words).order(:id).group_by(&:memory_id)
  end
end
