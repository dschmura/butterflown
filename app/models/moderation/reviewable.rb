module Moderation
  # A part of a memory, or a comment, as the admins' queue shows it: by the open items about it. The item policies
  # (ModerationHandling#review?) decide the same for an item's own page. See /docs/developer/moderation.
  module Reviewable
    extend ActiveSupport::Concern

    def reviewable_by?(user) = open_item_reviewed_by(user).present?

    # An open flag on it, on a part's whole memory when the part is the author's own, or an open request about a part.
    def open_item_reviewed_by(user)
      workspace = memory.workspace
      return unless user && workspace.memberships.kept.find_by(user: user)&.admin?

      routing = Routing.new(workspace)
      open_items.find { |item| item.handled_by?(user, routing: routing) || item.about?(user) }
    end

    private

    def open_items
      flags = Flag.open.where(workspace_id: memory.workspace_id)
      return flags.where(flaggable: self).to_a if is_a?(Comment)

      about_it = flags.where(flaggable: self)
      about_it = about_it.or(flags.where(flaggable: memory)) unless perspective?
      about_it.to_a + RemovalRequest.open.where(workspace_id: memory.workspace_id, memory_resource: self).to_a
    end
  end
end
