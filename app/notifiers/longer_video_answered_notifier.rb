# frozen_string_literal: true

# Tells someone what the site admins said about their longer video. See /docs/developer/longer-videos.
class LongerVideoAnsweredNotifier < ApplicationNotifier
  category :account_access
  severity :info
  record_preloads :workspace

  recipients { permitted_in_app([ record.user ]) }

  deliver_by :email do |config|
    config.mailer = "NotificationMailer"
    config.method = :longer_video_answered
    config.before_enqueue = -> { throw(:abort) unless deliver_email_now? }
    config.enqueue = true
  end

  notification_methods do
    def message
      render_safe_or_placeholder do
        workspace_name = event.record.workspace.name
        if event.record.approved_at
          I18n.t("notifications.longer_video_answered.approved", locale: recipient_locale, workspace_name:)
        else
          I18n.t("notifications.longer_video_answered.declined", locale: recipient_locale, workspace_name:)
        end
      end
    end

    def url
      render_safe_or_placeholder do
        Rails.application.routes.url_helpers.workspace_longer_video_request_path(present_or_gone!(event.record&.workspace))
      end
    end
  end
end
