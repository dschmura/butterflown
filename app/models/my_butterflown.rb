# What taking part leaves on someone's page “Your memories”, in the communities they still belong to, each read through
# the model rule that owns it: requests to answer and made, reflections to keep, mentions to answer, what they hid. /docs/developer/screens
class MyButterflown
  def initialize(user)
    @user = user
  end

  # Asked of them as the author and still open: sent to them, or relayed to them by an admin when the memory is
  # anonymous, until they answer it; after a "kept" a relayed request is the admins' again.
  def asked_of_you
    @asked_of_you ||= requests.open.where(resource_author: @user)
      .merge(RemovalRequest.to_author.or(RemovalRequest.where.not(relayed_at: nil).where(author_kept_at: nil))).order(:due_at).to_a
  end

  def your_requests
    @your_requests ||= requests.made_by(@user).order(created_at: :desc, id: :desc).to_a
  end

  # Their own reflections whose original is out of their sight, as the keeping rule decides. A hide of their own
  # isn't out of sight, so it never opens the offer.
  def reflections_to_keep
    @reflections_to_keep ||= MemoryResource.visible_to(@user).where(contributor: @user, kind: "written_reflection")
      .where.not(memory_id: Memory.visible_to(@user, counting_hidden_for_me: true).hiding_authors_blocked_by(@user).select(:id))
      .includes(:memory, :rich_text_words).order(:id).to_a.select { |reflection| reflection.keepable_by?(@user) }
      .tap { |kept| ActiveRecord::Associations::Preloader.new(records: kept.map(&:memory), associations: :workspace).call if kept.any? }
  end

  # Whole memories they hid, then single parts, each still theirs to see so it can be brought back. visible_to
  # already asks for a current membership, so a community they left drops out here too.
  def hidden_memories
    @hidden_memories ||= Memory.hidden_for(@user).includes(:author, workspace: :memberships).order(:id).to_a
  end

  def hidden_parts
    @hidden_parts ||= MemoryResource.visible_to(@user, counting_hidden_for_me: true)
      .where(id: PersonalHide.where(user: @user).select(:memory_resource_id))
      .includes(:contributor, memory: { workspace: :memberships }).order(:id).to_a
  end

  # Their mentions still waiting for an answer, in every community whose joining steps they've finished.
  def mentions_waiting
    @mentions_waiting ||= Mention.awaiting_answer_from(@user).count
  end

  def needs_you? = asked_of_you.any? || reflections_to_keep.any? || mentions_waiting.positive?

  def set_aside? = your_requests.any? || hidden_memories.any? || hidden_parts.any?

  def anything? = needs_you? || set_aside?

  private

  # Only where they are still a member: leaving, or being removed, takes a community's requests off this page.
  def communities = @user.memberships.kept.select(:workspace_id)

  def requests = RemovalRequest.where(workspace_id: communities).includes(:workspace)
end
