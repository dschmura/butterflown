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

  # Each year offered, with its count.
  def years_offered = parsed_page.css("[data-timeline-years] a").to_h { |link| link.css("> span:not(.sr-only)").map { it.children.first.text.strip } }

  it "opens at the year with the most the viewer can see, the earliest of those that tie" do
    community = lakeside
    author = member_in(community)
    %w[1984 1987 1987 1995 1995].each { happened(community, author, it) }
    3.times { private_memory(community, author).update!(happened: "2001") }
    sign_in(member_in(community))

    shown(community)

    expect(parsed_page.at_css("[data-timeline-year]")["data-timeline-year"]).to eq("1987")
  end

  it "shows a year's memories in the order they happened, the vaguest first" do
    community = lakeside
    author = member_in(community)
    winter, may, year, day, summer = %w[1987-24 1987-05 1987~ 1987-02-14 1987-22].map { happened(community, author, it) }
    later = happened(community, author, "1995-01")
    sign_in(member_in(community))

    expect(shown(community)).to eq([ year, day, may, summer, winter ].map(&:id))
    expect(parsed_page.at_css("title").text).to include("Timeline, 1987 – Lakeside School")
    expect(years_offered).to eq("1987" => "5", "1995" => "1")
    expect(parsed_page.at_css("[data-timeline-years] a[aria-current='page']")["href"]).to eq(address(community, 1987))
    expect(shown(community, year: "1995")).to eq([ later.id ])
  end

  it "keeps the memories with no date together, the newest first" do
    community = lakeside
    author = member_in(community)
    first, second = Array.new(2) { community_memory(community, author) }
    dated = happened(community, author, "1987")
    sign_in(member_in(community))

    expect(shown(community, year: "undated")).to eq([ second.id, first.id ])
    expect(years_offered).to eq("1987" => "1", "No date" => "2")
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
    expect(years_offered.keys).to eq([ "No date" ])
    expect(shown(community, year: "1987")).to be_empty
    expect(response.body).to include(I18n.t("workspaces.timelines.show.none_in_year"))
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
    expect(years_offered).to eq("1987" => "1")
  end

  it "goes to the nearest years with memories, either side" do
    community = lakeside
    author = member_in(community)
    %w[1984 1987 1995].each { happened(community, author, it) }
    community_memory(community, author)
    sign_in(member_in(community))
    neighbours = ->(year) { shown(community, year: year); parsed_page.css("nav[aria-label='#{I18n.t("workspaces.timelines.show.neighbours_label")}'] a").map { it.text.strip } }

    expect(neighbours.call("1984")).to eq([ "Later: 1987" ])
    expect(neighbours.call("1990")).to eq([ "Earlier: 1987", "Later: 1995" ])
    expect(neighbours.call("undated")).to eq([ "Earlier: 1995" ])
  end

  it "draws a bar for each year, in its place among the empty ones, once there are more than two" do
    community = lakeside
    author = member_in(community)
    %w[1984 1987 1987].each { happened(community, author, it) }
    sign_in(member_in(community))
    shown(community)
    expect(parsed_page.css("[data-timeline-overview]")).to be_empty

    happened(community, author, "1993")
    shown(community, year: "1987")

    bars = parsed_page.css("[data-timeline-overview] a")
    expect(bars.map { it["href"] }).to eq([ 1984, 1987, 1993 ].map { |year| address(community, year) })
    expect(bars.map { |bar| bar.css("rect").last.then { [ it["x"], it["height"] ] } }).to eq([ %w[1 50], %w[31 100], %w[91 50] ])
    expect(bars.map { it.at_css("title").text.squish }).to eq([ "1984: 1 memory", "1987: 2 memories", "1993: 1 memory" ])
  end

  it "leads each with when it happened, and goes by its title, its words or who shared it" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    titled = carnival(community, author, body: "The pond froze early.")
    untitled = happened(community, author, "1987-05", body: "We rowed before breakfast.")
    sign_in(member_in(community))

    shown(community)

    rows = [ titled, untitled ].map { parsed_page.at_css("[data-memory-card='#{it.id}']") }
    expect(rows.map { it.at_css("h3 a > span").children.first.text.strip }).to eq([ "Winter Carnival", "We rowed before breakfast." ])
    expect(rows.first.text.squish).to include("Winter 1987", "The pond froze early.", "Ana Ruiz")
    expect(rows.map { it.at_css("h3 a")["href"] }).to eq([ titled, untitled ].map { workspace_memory_path(community, it) })
  end

  it "tells a screen reader when each happened and who shared it, once, or when it was shared if it has no date" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    happened(community, author, "1987-02-14", title: "First night")
    happened(community, author, "1987-03").resources.where(kind: "written_reflection").destroy_all
    happened(community, author, "1987-04").resources.first.update!(content_warning: "An accident")
    community_memory(community, author, title: "Dinner")
    today = I18n.l(Date.current, format: :long)
    sign_in(member_in(community))
    names = ->(year) { shown(community, year: year); parsed_page.css("h3 a").map { it.text.squish } }

    expect(names.call("1987")).to eq([
      "First night, February 14, 1987, shared by Ana Ruiz",
      "A memory from Ana Ruiz, March 1987",
      "Content warning: An accident, shared by Ana Ruiz, #{today}"
    ])
    expect(names.call("undated")).to eq([ "Dinner, shared by Ana Ruiz, #{today}" ])
  end

  it "keeps what a content warning covers off the row, its date and title too" do
    community = lakeside
    memory = carnival(community, member_in(community), body: "The pond froze early.")
    memory.resources.first.update!(content_warning: "An accident")
    sign_in(member_in(community))

    shown(community)

    row = parsed_page.at_css("[data-memory-card='#{memory.id}']").text
    expect(row).to include("An accident")
    expect(row).not_to include("Winter Carnival")
    expect(row).not_to include("Winter 1987")
    expect(row).not_to include("froze")
  end

  it "says which are the viewer's own drafts, and never that they are shared" do
    community = lakeside
    author = member_in(community)
    private_memory(community, author).update!(happened: "1987")
    happened(community, author, "1988")
    sign_in(author)

    shown(community)
    expect(parsed_page.at_css("[data-memory-card]").text).to include(I18n.t("workspaces.memories.audience.only_me"))
    expect(parsed_page.at_css("[data-memory-card]").text).not_to include("shared by")

    shown(community, year: "1988")
    expect(parsed_page.at_css("[data-memory-card]").text).not_to include(I18n.t("workspaces.memories.audience.only_me"))
  end

  it "pages a year's memories in order, and offers the first page when there is nothing on one" do
    community = lakeside
    author = member_in(community)
    all = Array.new(21) { happened(community, author, "1987") }
    sign_in(member_in(community))

    expect(shown(community, year: "1987")).to eq(all.first(20).map(&:id))
    expect(shown(community, year: "1987", page: 2)).to eq([ all.last.id ])
    expect(shown(community, year: "1987", page: 3)).to be_empty
    expect(response.body).not_to include(I18n.t("workspaces.timelines.show.none_in_year"))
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

  it "is found from the feed and from Browse, and closed to anyone outside the community" do
    community = lakeside
    sign_in(member_in(community))
    [ workspace_path(community), workspace_browse_path(community) ].each do |page|
      get page
      expect(parsed_page.css("a[href='#{workspace_timeline_path(community)}']")).to be_present
    end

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
