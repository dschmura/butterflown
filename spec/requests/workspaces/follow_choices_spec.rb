require "rails_helper"

# The memory form's "This follows from…" search: memories the author can see whose words match, older ones beyond
# the newest the form lists included, keeping the one chosen while it stays in sight. /docs/developer/memories
RSpec.describe "Finding a memory to follow from", type: :request, community_members: true, taking_part: true do
  def offered = parsed_page.css("select#memory_follows_memory_id option").map { |option| option["value"] }.compact_blank.map(&:to_i)

  def as_frame = { "Turbo-Frame" => "follow-choices" }

  it "offers the memories whose words match, an older one past the form's newest included" do
    stub_const("Memory::Linking::PICKER_LIMIT", 1)
    community = lakeside
    author = member_in(community)
    older = community_memory(community, author, body: "The spring regatta.")
    community_memory(community, author, body: "Lunch.")
    sign_in(author)

    get workspace_follow_choices_path(community, q: "regatta"), headers: as_frame

    expect(response).to have_http_status(:ok)
    expect(offered).to eq([ older.id ])
    expect(parsed_page.at_css("[data-follow-status]")["data-follow-status"]).to eq(I18n.t("workspaces.follow_choices.found", count: 1))
  end

  it "keeps the one already chosen, and never offers the memory being changed" do
    community = lakeside
    author = member_in(community)
    chosen = community_memory(community, author, body: "Lunch.")
    mine = community_memory(community, author, body: "The regatta, after.")
    other = community_memory(community, author, body: "The regatta.")
    sign_in(author)

    get workspace_follow_choices_path(community, q: "regatta", memory_id: mine.id, chosen: chosen.id), headers: as_frame

    expect(offered).to contain_exactly(other.id, chosen.id)
    expect(parsed_page.at_css("select#memory_follows_memory_id option[selected]")["value"]).to eq(chosen.id.to_s)
  end

  it "drops a chosen memory the author can't see, as if none were chosen" do
    community = lakeside
    author = member_in(community)
    hidden = community_memory(community, member_in(community), body: "The regatta.", visibility: "only_me")
    sign_in(author)

    get workspace_follow_choices_path(community, q: "regatta", chosen: hidden.id), headers: as_frame

    expect(offered).to be_empty
    expect(parsed_page.at_css("select#memory_follows_memory_id option[selected]")).to be_nil
  end

  it "turns away a reader, who can't write a memory, and another author's memory" do
    community = lakeside
    author = member_in(community)
    reader = member_in(community, preset: "reader")
    theirs = community_memory(community, author)
    other = member_in(community)
    sign_in(reader)
    get workspace_follow_choices_path(community, q: "regatta"), headers: as_frame
    refused_reader = response.redirect_url
    sign_in(other)

    get workspace_follow_choices_path(community, q: "regatta", memory_id: theirs.id), headers: as_frame

    expect([ refused_reader, response.redirect_url ]).to all(eq(workspace_url(community)))
  end
end
