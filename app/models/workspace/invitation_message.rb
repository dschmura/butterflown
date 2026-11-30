class Workspace < ApplicationRecord
  # The admins' words at the top of an invitation email, with %{community} and %{inviter} filled in, or a
  # default that names both. The links and expiry note under it are fixed. See /docs/developer/joining.
  module InvitationMessage
    extend ActiveSupport::Concern

    LIMIT = 1000
    PLACEHOLDERS = %w[community inviter].freeze

    included do
      normalizes :invitation_message, with: ->(text) { text.strip.presence }
      validates :invitation_message, length: { maximum: LIMIT }
      validate :invitation_message_placeholders_known
    end

    def invitation_message_for(inviter:)
      template = invitation_message ||
        I18n.t("workspaces.invitation_message.default", app_name: I18n.t("application.name"), inviter: "%{inviter}", community: "%{community}")
      values = { "community" => name, "inviter" => inviter.full_name }
      # One pass, so a name that itself holds "%{inviter}" is never filled in again.
      template.gsub(/%\{(#{PLACEHOLDERS.join("|")})\}/) { values.fetch(Regexp.last_match(1)) }
    end

    private

    def invitation_message_placeholders_known
      unknown = invitation_message.to_s.scan(/%\{([^}]*)\}/).flatten.uniq - PLACEHOLDERS
      return if unknown.empty?

      errors.add(:invitation_message, :unknown_placeholder, placeholders: unknown.map { |placeholder| "%{#{placeholder}}" }.join(", "),
                                                            **PLACEHOLDERS.to_h { |known| [ known.to_sym, "%{#{known}}" ] })
    end
  end
end
