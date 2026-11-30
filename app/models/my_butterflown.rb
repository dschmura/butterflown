# What taking part leaves on someone's My Butterflown, across their communities, each read through the model
# rule that owns it: requests to answer and made, reflections to keep, what they hid. /docs/developer/screens
class MyButterflown
  def initialize(user)
    @user = user
  end

  # Asked of them as the author, still theirs to answer. A request about an anonymous memory never comes this way.
  def asked_of_you
    @asked_of_you ||= RemovalRequest.open.to_author.where(resource_author: @user).includes(:workspace).order(:due_at).to_a
  end

  def your_requests
    @your_requests ||= RemovalRequest.made_by(@user).includes(:workspace).order(created_at: :desc, id: :desc).to_a
  end

  # Their own reflections whose original is out of their sight, as the keeping rule decides.
  def reflections_to_keep
    @reflections_to_keep ||= MemoryResource.visible_to(@user).where(contributor: @user, kind: "written_reflection")
      .where.not(memory_id: Memory.visible_to(@user).hiding_authors_blocked_by(@user).select(:id))
      .includes(:memory).order(:id).to_a.select { |reflection| reflection.keepable_by?(@user) }
      .tap { |kept| ActiveRecord::Associations::Preloader.new(records: kept.map(&:memory), associations: :workspace).call if kept.any? }
  end

  # Whole memories they hid, then single parts, each still theirs to see so it can be brought back.
  def hidden_memories
    @hidden_memories ||= Memory.hidden_for(@user).includes(:author, workspace: :memberships).order(:id).to_a
  end

  def hidden_parts
    @hidden_parts ||= MemoryResource.visible_to(@user, counting_hidden_for_me: true)
      .where(id: PersonalHide.where(user: @user).select(:memory_resource_id))
      .includes(:contributor, memory: { workspace: :memberships }).order(:id).to_a
  end

  def anything? = [ asked_of_you, your_requests, reflections_to_keep, hidden_memories, hidden_parts ].any?(&:any?)
end
