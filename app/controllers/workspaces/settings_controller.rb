module Workspaces
  class SettingsController < ApplicationController
    include WorkspaceScoped

    PLAIN_MEGABYTES = /\A\d{1,6}(\.\d{1,7})?\z/

    helper_method :file_types_with_limits

    def edit
      authorize @workspace, policy_class: Workspaces::SettingsPolicy
    end

    def update
      authorize @workspace, policy_class: Workspaces::SettingsPolicy
      return refuse_malformed_file_limits unless file_limits_well_formed?

      @workspace.assign_attributes(settings_params)
      @workspace.file_limits = file_limits_from_form if params.dig(:workspace, :file_limits)
      if @workspace.save
        redirect_to edit_workspace_settings_path(@workspace), notice: t(".success")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def settings_params
      params.require(:workspace).permit(:max_members, :max_projects, :join_policy, :welcome, :invitation_message)
    end

    def file_limits_well_formed?
      submitted = params.dig(:workspace, :file_limits)
      submitted.nil? || submitted.is_a?(ActionController::Parameters)
    end

    def refuse_malformed_file_limits
      @workspace.errors.add(:file_limits, :invalid, message: t("stored_files.limits.errors.invalid"))
      render :edit, status: :unprocessable_entity
    end

    def file_types_with_limits
      StoredFiles.config.select { |_, ceilings| ceilings.is_a?(Hash) && ceilings[:enabled] != false }.keys.map(&:to_s)
    end

    def file_limits_from_form
      submitted = params.require(:workspace).require(:file_limits).permit(file_types_with_limits.index_with { [ :enabled, :size_mb ] })
      limits = @workspace.file_limits.deep_dup
      submitted.each do |file_type, fields|
        own = limits.fetch(file_type, {})
        own_setting(own, "enabled", false) if fields[:enabled] == "0"
        own.delete("enabled") if fields[:enabled] == "1"
        own_setting(own, "size", megabytes_to_bytes(fields[:size_mb])) if fields.key?(:size_mb)
        own.empty? ? limits.delete(file_type) : limits[file_type] = own
      end
      limits
    end

    def own_setting(own, key, value)
      value.nil? ? own.delete(key) : own[key] = value
    end

    def megabytes_to_bytes(text)
      return if text.blank?

      text.strip.match?(PLAIN_MEGABYTES) ? (BigDecimal(text.strip) * 1.megabyte).round : text
    end
  end
end
