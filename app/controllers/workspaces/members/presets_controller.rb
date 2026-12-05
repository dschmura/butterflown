module Workspaces
  module Members
    # Moving one member to another preset: a step short of removing them. Logged with the change.
    class PresetsController < ApplicationController
      include WorkspaceScoped
      include MemberAdmin

      limits_changes

      def update
        authorize @membership, :change_preset?
        preset = params.dig(:membership, :preset).to_s
        return redirect_to(record_page, alert: t(".unknown")) unless Membership::Preset::PRESETS.include?(preset)

        @membership.update!(preset: preset)
        redirect_to record_page, notice: t(".changed", name: @membership.user.full_name, preset: t("workspaces.members.records.show.presets.#{preset}.name"))
      end
    end
  end
end
