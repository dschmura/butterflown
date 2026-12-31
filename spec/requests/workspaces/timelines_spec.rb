require "rails_helper"

# A community's memories in the order they happened, inside what the viewer can see. /docs/developer/browsing
RSpec.describe "A community's timeline", type: :request, community_members: true, taking_part: true do
  def happened(community, author, date, **) = community_memory(community, author, **).tap { it.update!(happened: date) }

  def address(community, year) = workspace_timeline_path(community, year: year, anchor: "timeline-year-heading")

  # The memories on the page, in order.
  def shown(community, **params)
    get workspace_timeline_path(community, **params)
    parsed_page.css("[data-memory-card]").map { it["data-memory-card"].to_i }
  end

  # Each year on the ruler as it is read out, and how high its bar stands, if it has one.
  def ruler = parsed_page.css("[data-timeline-ruler] [data-year]").to_h { |year| [ year["title"], year.at_css("svg")&.[]("height")&.to_i ] }

  def years_with_memories = ruler.compact.keys

  def undated_offered = parsed_page.css("[data-timeline-years] a").last.text.squish

  it "opens at the year with the most the viewer can see, the earliest of those that tie" do
    community = lakeside
    author = member_in(community)
    %w[1984 1987 1987 1995 1995].each { happened(community, author, it) }
    3.times { private_memory(community, author).update!(happened: "2001") }
    sign_in(member_in(community))

    shown(community)

    expect(parsed_page.at_css("[data-timeline-year]")["data-timeline-year"]).to eq("1987")
  end

  it "tells apart the memories of one person that have no title or words, by when they happened or were added", :photos do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    bare = ->(happened) do
      community.post_memory(author: ana, visibility: "community", happened: happened, resources: [ { kind: "photo", photo: jpeg_upload, alt_text: "The dock" } ]).tap(&:save!)
    end
    [ "1987-02", "1987-06-14" ].each { bare.call(it) }
    travel_to(Time.zone.local(2026, 6, 15, 12)) { bare.call(nil) }
    sign_in(member_in(community))
    names = ->(year) { get(workspace_timeline_path(community, year: year)).then { parsed_page.css("[data-memory-card] h3 a").map { it.text.squish } } }

    expect(names.call(1987)).to eq([ "Ana Ruiz, February 1987", "Ana Ruiz, June 14, 1987" ])
    expect(names.call(Workspaces::TimelinesController::UNDATED)).to eq([ "Ana Ruiz, June 15, 2026" ])
  end

  it "shows a year's memories in the order they happened, the vaguest first" do
    community = lakeside
    author = member_in(community)
    winter, may, year, day, summer = %w[1987-24 1987-05 1987~ 1987-02-14 1987-22].map { happened(community, author, it) }
    later = happened(community, author, "1995-01")
    sign_in(member_in(community))

    expect(shown(community)).to eq([ year, day, may, summer, winter ].map(&:id))
    expect(parsed_page.at_css("title").text).to include("Timeline, 1987 – Lakeside School")
    expect(years_with_memories).to eq([ "1987, 5 memories", "1995, 1 memory" ])
    expect(parsed_page.at_css("[data-timeline-ruler] [aria-current='page']")["data-path"]).to eq(address(community, 1987))
    expect(shown(community, year: "1995")).to eq([ later.id ])
  end

  it "keeps the memories with no date together, the newest first" do
    community = lakeside
    author = member_in(community)
    first, second = Array.new(2) { community_memory(community, author) }
    dated = happened(community, author, "1987")
    sign_in(member_in(community))

    expect(shown(community, year: "undated")).to eq([ second.id, first.id ])
    expect(years_with_memories).to eq([ "1987, 1 memory" ])
    expect(undated_offered).to eq("No date, 2 memories")
    expect(shown(community)).to eq([ dated.id ])
  end

  it "puts a memory whose date is kept from the viewer among those with none, and never says its year" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = happened(community, author, "1987")
    memory.resources.first.hide_for!(viewer)
    sign_in(viewer)

    expect(shown(community, year: "undated")).to eq([ memory.id ])
    expect(ruler).to be_empty
    expect(undated_offered).to eq("No date, 1 memory")
    expect(shown(community, year: "1987")).to be_empty
    expect(response.body).to include(I18n.t("workspaces.timelines.show.none_in_year", year: 1987))
  end

  it "leaves out what the viewer can't see and authors they blocked, from the counts too" do
    community = lakeside
    author, blocked, viewer = Array.new(3) { member_in(community) }
    seen = happened(community, author, "1987")
    private_memory(community, author).update!(happened: "1987")
    happened(community, blocked, "1987")
    Block.create!(workspace: community, blocker: viewer, blocked: blocked)
    sign_in(viewer)

    expect(shown(community)).to eq([ seen.id ])
    expect(years_with_memories).to eq([ "1987, 1 memory" ])
  end

  it "goes to the nearest years with memories, either side" do
    community = lakeside
    author = member_in(community)
    %w[1984 1987 1995].each { happened(community, author, it) }
    community_memory(community, author)
    sign_in(member_in(community))
    neighbours = ->(year) { shown(community, year: year); parsed_page.css("nav[aria-label='#{I18n.t("workspaces.timelines.show.neighbours_label")}'] a > span:not([aria-hidden])").map { it.text.strip } }

    expect(neighbours.call("1984")).to eq([ "Later: 1987" ])
    expect(parsed_page.at_css("h2#timeline-year-heading + div > nav")).to be_present
    expect(neighbours.call("1990")).to eq([ "Earlier: 1987", "Later: 1995" ])
    expect(neighbours.call("undated")).to eq([ "Earlier: 1995" ])
  end

  it "stands every year on one ruler, a bar over each with memories, from a little before the first to this year" do
    travel_to Time.zone.local(2008, 6, 1)
    community = lakeside
    author = member_in(community)
    %w[1984 1987 1987 1993].each { happened(community, author, it) }
    sign_in(member_in(community))

    shown(community, year: "1987")

    expect(ruler.keys.map { it.to_i }).to eq((1982..2008).to_a)
    expect(ruler.compact).to eq("1984, 1 memory" => 16, "1987, 2 memories" => 32, "1993, 1 memory" => 16)
    expect(ruler).to include("1990, none you can see" => nil)
    expect(parsed_page.at_css("[data-timeline-ruler] [data-year='1990']")["data-path"]).to eq(address(community, 1990))
    expect(parsed_page.css("[data-timeline-ruler] [aria-current]").map { it["data-year"] }).to eq([ "1987" ])
    expect(parsed_page.at_css("[role='slider']").text.split.grep_v(/\A\d+s?\z/)).to be_empty
    offered = parsed_page.css("[data-timeline-years] select option")
    expect(offered.map { it["value"].to_i }).to eq((1982..2008).to_a)
    expect(offered.map(&:text)).to include("1987 (2)", "1990")
    expect(offered.select { it["selected"] }.map { it["value"] }).to eq([ "1987" ])
    expect(parsed_page.css("[data-decade]").map { it.text.strip }).to eq(%w[1980s 1990s 2000s])
  end

  it "stands what only the viewer can see on top of a year's bar, hollow, and says how many" do
    community = lakeside
    author = member_in(community)
    2.times { happened(community, author, "1987") }
    %w[1987 1995].each { private_memory(community, author).update!(happened: it) }
    bars = -> { parsed_page.css("[data-timeline-ruler] [data-year]:has(svg)").to_h { |year| [ year["title"], year.css("svg").map { [ it.key?("data-only-you"), it["height"] ] } ] } }
    sign_in(author)

    shown(community, year: "1987")

    expect(bars.call).to eq("1987, 3 memories, 1 only you can see" => [ [ true, "16" ], [ false, "32" ] ],
                            "1995, 1 memory, 1 only you can see" => [ [ true, "16" ] ])
    expect(parsed_page.at_css("[role='slider']")["aria-valuetext"]).to eq("1987, 3 memories, 1 only you can see")

    sign_in(member_in(community))
    shown(community, year: "1987")

    expect(bars.call).to eq("1987, 2 memories" => [ [ false, "32" ] ])
  end

  it "explains the hollow bars to someone who has them, and to nobody else" do
    community = lakeside
    author = member_in(community)
    happened(community, author, "1987")
    private_memory(community, author).update!(happened: "1995")
    key = -> { parsed_page.at_css("[data-timeline-years] [data-timeline-key]")&.text&.squish }
    sign_in(author)

    shown(community)
    expect(key.call).to eq("Hollow bars are memories only you can see.")

    sign_in(member_in(community))
    shown(community)
    expect(key.call).to be_nil
  end

  it "shows twenty years at least, and skips the middle of a gap longer than a lifetime" do
    travel_to Time.zone.local(2026, 6, 1)
    community = lakeside
    author = member_in(community)
    happened(community, author, "2025")
    sign_in(member_in(community))
    shown(community)
    expect(ruler.keys.map { it.to_i }).to eq((2007..2026).to_a)

    happened(community, author, "1087")
    shown(community)

    expect(ruler.keys.map { it.to_i }).to eq([ 1085, 1086, 1087, 1088, 1089, 2023, 2024, 2025, 2026 ])
    expect(parsed_page.css("[data-timeline-break]").size).to eq(1)
  end

  it "has no ruler while no memory has a year" do
    community = lakeside
    community_memory(community, member_in(community))
    sign_in(member_in(community))

    expect(shown(community).size).to eq(1)
    expect(parsed_page.css("[data-timeline-ruler]")).to be_empty
    expect(parsed_page.css("[data-timeline-years] select")).to be_empty
    expect(undated_offered).to eq("No date, 1 memory")
  end

  it "shows each on the feed's card, with when it happened and who shared it, but not the day it was added" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    titled = carnival(community, author, body: "The pond froze early.")
    untitled = happened(community, author, "1987-05", body: "We rowed before breakfast.")
    sign_in(member_in(community))
    cards = -> { [ titled, untitled ].map { parsed_page.at_css("[data-memory-card='#{it.id}']").text.squish } }
    today = I18n.l(Date.current, format: :long)
    get workspace_path(community)
    expect(cards.call).to all(include(today))

    shown(community)

    expect(cards.call.first).to include("Winter 1987", "Winter Carnival from Ana Ruiz", "The pond froze early.")
    expect(cards.call.last).to include("May 1987", "Ana Ruiz, “We rowed before breakfast.”")
    expect(cards.call.join).not_to include(today)
  end

  it "keeps what a content warning covers off the card, its date and title too" do
    community = lakeside
    memory = carnival(community, member_in(community), body: "The pond froze early.")
    memory.resources.first.update!(content_warning: "An accident")
    sign_in(member_in(community))

    shown(community)

    card = parsed_page.at_css("[data-memory-card='#{memory.id}']").text
    expect(card).to include("An accident")
    expect(card).not_to include("Winter Carnival")
    expect(card).not_to include("Winter 1987")
    expect(card).not_to include("froze")
  end

  it "says which are the viewer's own drafts" do
    community = lakeside
    author = member_in(community)
    private_memory(community, author).update!(happened: "1987")
    happened(community, author, "1988")
    sign_in(author)

    shown(community)
    badge = parsed_page.at_css("[data-memory-card] [data-variant]")
    expect(badge.text.squish).to eq("Only you can see this")
    expect(badge.at_css("svg[aria-hidden=true]")).to be_present

    shown(community, year: "1988")
    expect(parsed_page.at_css("[data-memory-card]").text).not_to include("Only you can see this")
  end

  it "pages a year's memories in order, and offers the first page when there is nothing on one" do
    community = lakeside
    author = member_in(community)
    all = Array.new(21) { happened(community, author, "1987") }
    sign_in(member_in(community))

    expect(shown(community, year: "1987")).to eq(all.first(20).map(&:id))
    expect(shown(community, year: "1987", page: 2)).to eq([ all.last.id ])
    expect(shown(community, year: "1987", page: 3)).to be_empty
    expect(response.body).not_to include(I18n.t("workspaces.timelines.show.none_in_year", year: 1987))
    expect(parsed_page.css("a[href='#{address(community, 1987)}']").map { it.text.strip }).to include(I18n.t("workspaces.timelines.show.first_page"))
  end

  it "says when there is nothing, and opens as if no year were asked for when it isn't one" do
    community = lakeside
    sign_in(member_in(community))
    expect(shown(community)).to be_empty
    expect(response.body).to include(I18n.t("workspaces.timelines.show.empty"))

    memory = happened(community, member_in(community), "1987")

    expect(shown(community, year: "1980s")).to eq([ memory.id ])
    expect(shown(community, year: [ "1995" ])).to eq([ memory.id ])
  end

  it "offers to add a memory from the year shown, one with nothing in it too, but not from one to come" do
    community = lakeside
    happened(community, member_in(community), "1987")
    sign_in(member_in(community))
    offered = lambda do |year|
      shown(community, year: year)
      parsed_page.css("[data-timeline-year] a[href^='#{new_workspace_memory_path(community)}']").map { [ it.text.strip, it["href"] ] }
    end
    link = ->(year) { [ I18n.t("workspaces.timelines.show.add_from", year: year), new_workspace_memory_path(community, year: year) ] }

    expect(offered.call(1987)).to eq([ link.call(1987) ])
    expect(offered.call(1994)).to eq([ link.call(1994) ])
    expect(response.body).to include(I18n.t("workspaces.timelines.show.none_in_year", year: 1994))
    expect(offered.call(Date.current.year + 1)).to be_empty
    expect(offered.call("undated")).to be_empty
  end

  it "doesn't offer it where nothing new can be shared" do
    community = lakeside
    happened(community, member_in(community), "1987")
    sign_in(member_in(community))
    community.archive!

    shown(community, year: "1994")

    expect(response.body).to include(I18n.t("workspaces.timelines.show.none_in_year", year: 1994))
    expect(response.body).not_to include(I18n.t("workspaces.timelines.show.add_from", year: 1994))
  end

  it "is found from the feed, and closed to anyone outside the community" do
    community = lakeside
    sign_in(member_in(community))
    get workspace_path(community)
    expect(parsed_page.css("a[href='#{workspace_timeline_path(community)}']")).to be_present

    sign_in(create(:user))
    get workspace_timeline_path(community)
    expect(response).not_to have_http_status(:ok)
  end

  it "asks the database the same number of questions for many memories as for one" do
    community = lakeside
    author = member_in(community)
    happened(community, author, "1987")
    sign_in(member_in(community))
    selects_for(workspace_timeline_path(community))
    one = selects_for(workspace_timeline_path(community))
    8.times { happened(community, author, "1987-0#{it + 1}") }

    expect(selects_for(workspace_timeline_path(community))).to eq(one)
  end
end
