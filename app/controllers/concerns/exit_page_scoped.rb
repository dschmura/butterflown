# The signed-in person's own exit page for the community in the path; anyone else's, or one past its 90 days, is not
# found. Deleting from it shares one hourly allowance. See /docs/developer/leaving.
module ExitPageScoped
  extend ActiveSupport::Concern

  DELETIONS_AN_HOUR = 60

  included do
    before_action :set_exit_page
  end

  class_methods do
    def limits_deletions(only:)
      rate_limit to: DELETIONS_AN_HOUR, within: 1.hour, only: only, name: "exit_deletions", by: -> { Current.user.id },
        with: -> { redirect_to exit_path(params[:exit_slug]), alert: t("exits.rate_limited") }
    end
  end

  private

  def set_exit_page
    @exit_page = ExitPage.find(Current.user, params[:exit_slug])
  end

  # Removed for cause, they keep a copy but only the admins delete: asked anyway, it's not found.
  def require_deleting_allowed
    raise ActiveRecord::RecordNotFound unless @exit_page.deleting_allowed?
  end
end
