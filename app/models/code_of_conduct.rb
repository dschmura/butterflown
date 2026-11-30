# The code of conduct. Changing its words (config/locales/en/code_of_conduct.en.yml) means a new
# VERSION, so each agreement on record names the words agreed to. See /docs/developer/joining.
module CodeOfConduct
  VERSION = "2026-11-30".freeze

  # How to reach the people who run Butterflown, from OPERATOR_CONTACT: an email address or a web address.
  def self.contact
    Rails.configuration.x.operator.contact.presence
  end

  # Where the contact links: mail for an email address, the address itself for a web address, otherwise nowhere.
  def self.contact_href
    case contact
    when URI::MailTo::EMAIL_REGEXP then "mailto:#{contact}"
    when %r{\Ahttps?://\S+\z} then contact
    end
  end
end
