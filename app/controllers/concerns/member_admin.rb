# An admin acting on one member's place here, past or present; no membership here is not found, and changes count
# against the moderation limit. See /docs/developer/moderation.
module MemberAdmin
  extend ActiveSupport::Concern

  included do
    before_action :set_membership
  end

  class_methods do
    def limits_changes(**options)
      rate_limit to: ModerationItems::CHANGES_AN_HOUR, within: 1.hour, scope: "moderation", name: "moderation",
        by: -> { Current.user.id },
        with: -> { redirect_to workspace_members_path(@workspace), alert: t("workspaces.moderation.rate_limited") }, **options
    end
  end

  private

  def set_membership
    @membership = @workspace.memberships.includes(:user, :role).find(params[:member_id])
  end

  def record_page = workspace_member_record_path(@workspace, @membership)
end
