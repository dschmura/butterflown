require "rails_helper"

# A day is the reader's own: nine in the evening in Detroit is already tomorrow in UTC, where times are kept.
RSpec.describe "Dates in your own time zone", type: :request, community_members: true, taking_part: true do
  def reader_in(community, zone)
    member_in(community).tap { |reader| (reader.preferences || reader.create_preferences!).update!(timezone: zone) }
  end

  def memory_posted_at(community, time)
    travel_to(time) { community_memory(community, member_in(community)) }
  end

  def shown_day = parsed_page.at_css("article header time").text

  it "shows a memory posted in the evening under that day, and under the next one further east" do
    community = lakeside
    memory = memory_posted_at(community, Time.utc(2026, 12, 27, 2, 0))

    days = [ "America/Detroit", "Europe/Tallinn" ].map do |zone|
      sign_in(reader_in(community, zone))
      get workspace_memory_path(community, memory)
      shown_day
    end

    expect(days).to eq([ "December 26, 2026", "December 27, 2026" ])
  end

  it "falls back to UTC for someone whose time zone isn't known" do
    community = lakeside
    memory = memory_posted_at(community, Time.utc(2026, 12, 27, 2, 0))
    sign_in(reader_in(community, nil))

    get workspace_memory_path(community, memory)

    expect(shown_day).to eq("December 27, 2026")
  end
end
