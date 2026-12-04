module Settings
  # Deleting your account, after a recent proof of who you are and a tick that you understand; a community's only
  # owner chooses a successor first. See /docs/developer/leaving.
  class AccountDeletionsController < ApplicationController
    layout "settings"

    REQUESTS_AN_HOUR = 5

    rate_limit to: REQUESTS_AN_HOUR, within: 1.hour, only: :create, name: "account_deletions", by: -> { Current.user.id },
      with: -> { redirect_to new_settings_account_deletion_path, alert: t("settings.account_deletions.rate_limited") }

    before_action -> { require_reauthentication!(force: true) }

    def new
      authorize Current.user, policy_class: Settings::AccountDeletionPolicy
      @sole_owned = sole_owned_communities
    end

    def create
      authorize Current.user, policy_class: Settings::AccountDeletionPolicy
      @sole_owned = sole_owned_communities
      @missing_understanding = params.dig(:account_deletion, :understood) != "1"
      return render(:new, status: :unprocessable_content) if @missing_understanding

      Current.user.request_deletion!(remove_name: params.dig(:account_deletion, :remove_name) == "1")
      redirect_to farewell_path(on: Current.user.deletion_due_on.iso8601), status: :see_other
    rescue Membership::LastOwner
      render :new, status: :unprocessable_content
    end

    private

    # Communities where they are the only owner: deleting waits until they choose someone else.
    def sole_owned_communities
      Current.user.memberships.kept.includes(:workspace, :role).select(&:owner?)
        .reject { |membership| membership.workspace.personal? || Membership.other_kept_owners(membership.workspace_id, excluding: membership.id).exists? }
        .map(&:workspace)
    end
  end
end
