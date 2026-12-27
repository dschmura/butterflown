require "rails_helper"

# Times are kept in UTC, so a time's own to_date is tomorrow for someone in Detroit after seven in the evening.
RSpec.describe "Code smell: a page shows days in its reader's time zone" do
  allowed = {
    "app/views/settings/account_deletions/new.html.erb" => "the deletion date, which has to match User#deletion_due_on",
    "app/helpers/exits_helper.rb" => "the day they left, which ExitPage#ends_on counts from",
    "app/helpers/timezones_helper.rb" => "viewer_day itself"
  }

  it "uses viewer_day, not to_date" do
    files = Rails.root.glob("app/{views,helpers}/**/*.{erb,rb}").map { |path| path.relative_path_from(Rails.root).to_s }
    # The operators' own pages say UTC days, but for the ledger, which has a zone of its own.
    checked = files.reject { |file| file.include?("/operations/") || allowed.key?(file) }

    found = checked.flat_map do |file|
      Rails.root.join(file).readlines.each_with_index.filter_map { |line, n| "#{file}:#{n + 1}" if line.match?(/(_at|\))\.to_date\b/) }
    end

    expect(found).to be_empty, "Use viewer_day(time) in place of time.to_date:\n  #{found.join("\n  ")}"
  end
end
