# The open item about a part or a comment that this admin's queue shows them, if any: an open flag on it, on a part's
# whole memory when the part is the author's own, or an open request about a part. See /docs/developer/moderation.
module OpenItemsAboutAPart
  private

  def reviewable_item_about(resource)
    open_items_about(resource).find { |item| policy(item).tap { |found| found.routing = routing }.review? }
  end

  def open_items_about(resource)
    return Flag.open.where(workspace: @workspace, flaggable: resource).to_a if resource.is_a?(Comment)

    flags = Flag.open.where(workspace: @workspace, flaggable: resource)
    flags = flags.or(Flag.open.where(workspace: @workspace, flaggable: resource.memory)) if resource.contributor_id == resource.memory.author_id
    flags.to_a + RemovalRequest.open.where(workspace: @workspace, memory_resource: resource).to_a
  end

  def routing = @routing ||= ::Moderation::Routing.new(@workspace)
end
