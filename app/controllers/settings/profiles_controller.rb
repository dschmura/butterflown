module Settings
  class ProfilesController < ApplicationController
    layout "settings"

    # Changing your email is a factor change — confirm identity first. This
    # replaces the old current-password gate, which locked passwordless users
    # out of email changes entirely.
    before_action :require_reauthentication!, only: :update, if: :email_change_requested?
    rate_limit to: 5, within: 3.minutes, only: :update, if: :email_change_requested?,
      by: -> { Current.user&.id || request.remote_ip },
      with: -> { redirect_to edit_settings_profile_path, alert: t("settings.profiles.update.rate_limited") }

    def edit
      @user = Current.user
      authorize @user, policy_class: Settings::ProfilePolicy
      @user = with_typed(flash[:typed]) if flash[:typed]
    end

    def update
      @user = Current.user
      authorize @user, policy_class: Settings::ProfilePolicy

      if email_change_requested?
        handle_email_change
      else
        handle_profile_update
      end
    end

    private

    def profile_params
      params.require(:user).permit(:first_name, :last_name, :email_address)
    end

    def typed_to_keep = profile_params.to_h

    # A copy, so nothing that saves Current.user can save an address nobody has submitted.
    def with_typed(typed)
      User.find(Current.user.id).tap { |user| user.assign_attributes(typed) }
    end

    def email_change_requested?
      new_email = params.dig(:user, :email_address)
      new_email.present? && User.normalize_value_for(:email_address, new_email) != Current.user.email_address
    end

    def handle_email_change
      name_attrs = profile_params.to_h.slice("first_name", "last_name").compact
      @user.assign_attributes(name_attrs) if name_attrs.any?

      if User::EmailChange.new(@user).initiate!(profile_params[:email_address])
        @user.save! if @user.changed?
        AuthenticationMailer.email_change_verification(@user).deliver_later
        AuthenticationMailer.email_change_notification(@user).deliver_later
        redirect_to edit_settings_profile_path, notice: t("settings.profiles.update.verification_sent", email: @user.pending_email)
      else
        @user.errors.add(:email_address, :invalid) if @user.errors.delete(:pending_email)
        render :edit, status: :unprocessable_entity
      end
    end

    def handle_profile_update
      if @user.update(profile_params.except(:email_address))
        redirect_to edit_settings_profile_path, notice: t("settings.profiles.update.success")
      else
        render :edit, status: :unprocessable_entity
      end
    end
  end
end
