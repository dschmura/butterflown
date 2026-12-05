# The code of conduct's words are in config/locales/en/code_of_conduct.en.yml, with the date they were last
# revised; see /docs/developer/joining.
module CodeOfConduct
  # The wording an agreement names: the date the words were last revised.
  def self.version
    User.code_of_conduct_revised_on.iso8601
  end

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
