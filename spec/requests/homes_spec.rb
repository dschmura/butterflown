require "rails_helper"

RSpec.describe "Your memories", type: :request, community_members: true do
  def posted(community, author, body, visibility: "only_me", **attrs)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ], visibility: visibility, **attrs).tap(&:save!)
  end

  def section(name) = Nokogiri::HTML(response.body).at_css("[data-home-section='#{name}']")

  def rows(name) = section(name).css("[data-home-memory]").map { |row| row["data-home-memory"].to_i }

  it "lists my drafts and what I've shared, by community, and nobody else's" do
    lakeside_school = lakeside
    hillcrest = lakeside(name: "Hillcrest Camp")
    me = member_in(lakeside_school)
    create(:membership, workspace: hillcrest, user: me)
    draft = posted(lakeside_school, me, "A draft at Lakeside.")
    other_draft = posted(hillcrest, me, "A draft at Hillcrest.")
    shared = posted(lakeside_school, me, "Shared at Lakeside.", visibility: "community")
    someone = member_in(lakeside_school)
    posted(lakeside_school, someone, "Someone else's draft.")
    posted(lakeside_school, someone, "Someone else's shared memory.", visibility: "community")
    posted(lakeside_school, someone, "Shared with me by name.", visibility: "specific_people", person_ids: [ me.id ])
    posted(lakeside_school, me, "Deleted.").discard!
    sign_in(me)

    get home_path

    expect(response).to have_http_status(:ok)
    expect(rows(:drafts)).to contain_exactly(draft.id, other_draft.id)
    expect(rows(:shared)).to eq([ shared.id ])
    expect(section(:drafts).text).to include("Lakeside School", "Hillcrest Camp")
    expect(response.body).not_to include("Someone else", "Shared with me by name.", "Deleted.")
    expect(section(:drafts).at_css("a[href='#{edit_workspace_memory_path(lakeside_school, draft)}']").text.squish).to match(/\AKeep writing .+A draft at Lakeside/)
    expect(section(:shared).at_css("a[href='#{workspace_memory_path(lakeside_school, shared)}']")).to be_present
  end

  it "heads each list itself, with no heading over both" do
    community = lakeside
    me = member_in(community)
    posted(community, me, "A draft.")
    sign_in(me)

    get home_path

    expect(Nokogiri::HTML(response.body).css("main h2").map { it.text.squish }).to eq([ "Not shared yet (1)", "Shared (0)" ])
  end

  it "shows each on the community page's card, saying when it happened" do
    community = lakeside
    me = member_in(community)
    memory = posted(community, me, "By the lake.", visibility: "community", title: "The regatta", happened: "1984")
    sign_in(me)

    get home_path

    card = section(:shared).at_css("[data-memory-card='#{memory.id}']")
    expect(card.at_css("[data-memory-when-where]").text).to include("1984")
    expect(card.css("a").map { it["href"] }).to eq([ workspace_memory_path(community, memory) ])
  end

  it "names the community on a card only for someone in more than one" do
    community = lakeside
    me = member_in(community)
    posted(community, me, "By the lake.", visibility: "community")
    sign_in(me)

    get home_path
    expect(section(:shared).text).not_to include("Lakeside School")

    create(:membership, workspace: lakeside(name: "Hillcrest Camp"), user: me)
    get home_path
    expect(section(:shared).at_css("[data-memory-community]").text).to eq("Lakeside School")
  end

  it "keeps what is under a content warning off the card" do
    community = lakeside
    me = member_in(community)
    posted(community, me, "The day we lost him.", content_warning: "Loss")
    sign_in(me)

    get home_path

    expect(section(:drafts).text).to include("Loss")
    expect(section(:drafts).text).not_to include("The day we lost him.")
  end

  it "leaves out what I wrote but can no longer see, in a community I left" do
    community = lakeside
    me = member_in(community)
    posted(community, me, "From before I left.", visibility: "community")
    community.memberships.find_by!(user: me).leave!
    sign_in(me)

    get home_path

    expect(response.body).not_to include("From before I left.")
    note = Nokogiri::HTML(response.body).at_css("[data-home-exits]")
    expect(note.text.squish).to include(I18n.t("homes.show.left_communities", count: 1))
    expect(note.at_css("a")["href"]).to eq(exits_path)
  end

  it "says nothing about communities left when there are none" do
    me = member_in(lakeside)
    sign_in(me)

    get home_path

    expect(Nokogiri::HTML(response.body).at_css("[data-home-exits]")).to be_nil
  end

  it "shows twenty at a time" do
    community = lakeside
    me = member_in(community)
    21.times { |n| posted(community, me, "Draft #{n}.") }
    sign_in(me)

    get home_path
    first = rows(:drafts)
    get home_path(page: 2)

    expect(first.size).to eq(20)
    expect(rows(:drafts).size).to eq(1)
  end

  it "comes to everything not shared yet before what is shared, however old it is" do
    community = lakeside
    me = member_in(community)
    draft = posted(community, me, "An old draft.")
    20.times { |n| posted(community, me, "Shared #{n}.", visibility: "community") }
    sign_in(me)

    get home_path

    expect(rows(:drafts)).to eq([ draft.id ])
    expect(rows(:shared).size).to eq(19)
    expect(section(:shared).at_css("h2").text).to eq("Shared (20)")

    get home_path(page: 2)
    expect(section(:drafts)).to be_nil
    expect(rows(:shared).size).to eq(1)
  end

  it "welcomes someone with nothing yet, and points them to their communities" do
    sign_in(create(:user))

    get home_path

    page = Nokogiri::HTML(response.body)
    expect(page.text).to include(I18n.t("homes.show.nothing_yet"))
    expect(page.css("main a[href='#{workspaces_path}']").map { |link| link.text.squish }).to include(I18n.t("homes.show.go_share"))
  end

  it "asks someone signed out to sign in" do
    get home_path

    expect(response).to redirect_to(new_session_path)
  end
end
