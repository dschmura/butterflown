# One item for the admins' screens, found only by an admin the queue shows it to, so an id can't tell them an item
# routed past them exists; writes share an hourly limit. See /docs/developer/moderation.
module ModerationItems
  extend ActiveSupport::Concern

  # Far more than a busy week of moderation; past it, an admin's changes wait.
  CHANGES_AN_HOUR = 60
  REVEALS_AN_HOUR = 10

  class_methods do
    def limits_changes(**options)
      rate_limit to: CHANGES_AN_HOUR, within: 1.hour, scope: "moderation", name: "moderation", by: -> { Current.user.id },
        with: -> { redirect_to workspace_moderation_path(@workspace), alert: t("workspaces.moderation.rate_limited") }, **options
    end
  end

  private

  def find_item(kind, id)
    item = kind.where(workspace: @workspace).find(id)
    raise ActiveRecord::RecordNotFound unless policy(item).review?

    authorize item, :review?
  end

  # Under its lock, someone else answered first, or it stopped being theirs to answer.
  def already_handled
    redirect_to workspace_moderation_path(@workspace), alert: t("workspaces.moderation.already")
  end
end
