module Settings
  # How someone appears when mentioned, chosen for each community they belong to: approve each mention first,
  # or okay appearing. Only their own current memberships. See /docs/developer/mentions.
  class MentionSettingsController < ApplicationController
    layout "settings"

    before_action :set_memberships

    def edit
      authorize @memberships, policy_class: Settings::MentionSettingsPolicy
    end

    def update
      authorize @memberships, policy_class: Settings::MentionSettingsPolicy
      chosen = params.fetch(:mention_settings, {}).permit(*@memberships.map { |membership| membership.workspace_id.to_s })

      Membership.transaction do
        @memberships.each { |membership| membership.update!(mention_setting: chosen[membership.workspace_id.to_s]) if chosen.key?(membership.workspace_id.to_s) }
      end
      redirect_to edit_settings_mention_settings_path, notice: t(".saved")
    rescue ActiveRecord::RecordInvalid
      set_memberships
      flash.now[:alert] = t(".unknown")
      render :edit, status: :unprocessable_content
    end

    private

    def set_memberships
      @memberships = Current.user.memberships.kept.includes(:workspace).sort_by { |membership| membership.workspace.name }
    end
  end
end
