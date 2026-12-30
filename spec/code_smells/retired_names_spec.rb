require "rails_helper"

# Words the app no longer uses for a thing, so a new string doesn't bring one back. /docs/developer/i18n
RSpec.describe "Code smell: the app's words use its current names" do
  # Whole prose, where these are ordinary English rather than the name of something in the app.
  prose = %w[brand.en.yml pages.en.yml code_of_conduct.en.yml]
  retired = {
    /\bshare a memory\b/i => "Add a memory",
    /\bmy (?:%\{app_name\}|butterflown)/i => "Your memories",
    /\breflect(?:s|ions?)?\b/i => "Add what you remember",
    /\bmention someone\b/i => "Name someone who was there"
  }

  def strings_in(value) = value.is_a?(Hash) ? value.values.flat_map { strings_in(it) } : Array(value).flatten.grep(String)

  retired.each do |old, current|
    it "says “#{current}”, not #{old.source.gsub('\b', '').inspect}" do
      files = Rails.root.glob("config/locales/en/*.yml").reject { prose.include?(it.basename.to_s) }

      offenders = files.flat_map { |file| strings_in(YAML.load_file(file, aliases: true)).grep(old).map { "#{file.basename}: #{it}" } }

      expect(offenders).to be_empty, "Say “#{current}” instead:\n  #{offenders.join("\n  ")}"
    end
  end
end
