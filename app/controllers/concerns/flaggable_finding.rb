# What a flag or direct hide may be about, found among what they see here (their own hides counting); anything else
# is nil, refused like what they can't see, so ids can't be probed. See /docs/developer/moderation.
module FlaggableFinding
  private

  def flaggable(type, id)
    return unless Flag::FLAGGABLE_TYPES.include?(type)

    found = type.constantize.visible_to(Current.user, counting_hidden_for_me: true)
    here = Memory.visible_to(Current.user, counting_hidden_for_me: true).where(workspace: @workspace)
    found = type == "Memory" ? found.where(workspace: @workspace) : found.where(memory_id: here.select(:id))
    found.find_by(id: id)
  end
end
