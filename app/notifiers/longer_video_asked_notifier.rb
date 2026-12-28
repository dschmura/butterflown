# frozen_string_literal: true

# Tells the site admins that someone would like to add a longer video. See /docs/developer/longer-videos.
class LongerVideoAskedNotifier < ApplicationNotifier
  category :account_access
  severity :info
  record_preloads :user, :workspace

  recipients do
    permitted_in_app(User.not_suspended.where(id: Operatorship.kept.select(:user_id)).to_a)
  end

  deliver_by :email do |config|
    config.mailer = "NotificationMailer"
    config.method = :longer_video_asked
    config.before_enqueue = -> { throw(:abort) unless deliver_email_now? }
    config.enqueue = true
  end

  notification_methods do
    def message
      render_safe_or_placeholder do
        I18n.t("notifications.longer_video_asked.message", locale: recipient_locale, user_name: event.record.user.full_name,
                                                           workspace_name: event.record.workspace.name)
      end
    end

    def url = Rails.application.routes.url_helpers.operations_longer_video_requests_path
  end
end
