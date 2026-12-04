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

    # Removing for cause and clearing after it are routed like an item about that member: an admin with a block
    # either way, or part of an open item with them, finds nothing to act on, the answer an unknown id gets.
    def routed_like_an_item
      before_action { raise ActiveRecord::RecordNotFound unless routing.acts_on_member?(Current.user, @membership.user_id) }
    end
  end

  private

  def set_membership
    @membership = @workspace.memberships.includes(:user, :role).find(params[:member_id])
  end

  def routing = @routing ||= ::Moderation::Routing.new(@workspace)

  def record_page = workspace_member_record_path(@workspace, @membership)
end
