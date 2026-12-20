# The code of conduct's words are in config/locales/en/code_of_conduct.en.yml, with the date they were last
# revised; see /docs/developer/joining.
module CodeOfConduct
  # The wording an agreement names: the date the words were last revised.
  def self.version
    User.code_of_conduct_revised_on.iso8601
  end
end
