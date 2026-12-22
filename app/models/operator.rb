# The people who run this app, as the pages that send someone to them name them. See /docs/developer/users-and-workspaces.
module Operator
  # How to reach them, from OPERATOR_CONTACT: an email address, a web address, or nil when unset.
  def self.contact = Rails.configuration.x.operator.contact.to_s.strip.presence

  # An email address mails; "?" or "%" could smuggle in headers such as bcc, so neither links.
  def self.contact_href
    case contact
    when /[?%]/ then nil
    when URI::MailTo::EMAIL_REGEXP then "mailto:#{contact}"
    when %r{\Ahttps?://\S+\z} then contact
    end
  end
end
