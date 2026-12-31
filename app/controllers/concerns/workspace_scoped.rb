module WorkspaceScoped
  extend ActiveSupport::Concern
  include JoiningGate

  included do
    before_action :set_workspace
    before_action :require_finished_joining
    before_action :touch_membership_last_accessed
  end

  private

  # A new member takes the joining steps, the code of conduct among them, before anything else in the
  # community. Every skip is listed in spec/code_smells/community_reads_are_joining_gated_spec.rb.
  def require_finished_joining
    return unless joining_unfinished_in?(@workspace)

    # A notice on its way (just signed up, just joined) goes on to the steps and says enough; otherwise say why.
    flash.keep
    return redirect_to(workspace_joining_path(@workspace)) if flash.any?

    flash[:finish_joining] = t("workspaces.joinings.finish_first")
    redirect_to workspace_joining_path(@workspace)
  end

  def set_workspace
    slug = params[:workspace_slug] || params[:slug]
    @workspace = Current.user.workspaces.kept.find_by!(slug: slug)
    Current.workspace = @workspace
    # Locked gate. Redirect target MUST be workspaces_path — the nearest
    # existing pattern (user_not_authorized -> workspace_path) would
    # re-trigger this same gate in an infinite loop.
    redirect_to workspaces_path, alert: t("workspaces.locked_notice") if @workspace.suspended?
  rescue ActiveRecord::RecordNotFound
    redirect_to workspaces_path, alert: t("workspaces.not_found")
  end

  # At most one stamp per TOUCH_WINDOW (#171), unless they have been in another community since: the latest stamp
  # is where they were last (User#last_community). A failed touch is reported, never raised.
  TOUCH_WINDOW = 5.minutes

  def touch_membership_last_accessed
    return unless Current.user && Current.workspace

    latest = Current.user.memberships.select("MAX(last_accessed_at)")
    Membership
      .where(user_id: Current.user.id, workspace_id: Current.workspace.id, discarded_at: nil)
      .where("last_accessed_at IS NULL OR last_accessed_at < ? OR last_accessed_at < (?)", TOUCH_WINDOW.ago, latest)
      .update_all(last_accessed_at: Time.current)
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { touch_membership_for_user: Current.user&.id })
  end
end
