require "rails_helper"

# The box that tags an item where it stands, as the server answers its frame. /docs/developer/tags
RSpec.describe "The tag box on a memory", type: :request, community_members: true, taking_part: true do
  def frame(target) = { "Turbo-Frame" => target.is_a?(Memory) ? "tags-on-memory" : "tags-on-#{target.id}" }

  def words_offered = parsed_page.css("[role=option]").map(&:text)

  it "offers the words the viewer knows, and never one only on what they can't see or already on the item" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.tag_with("1998", by: author)
    community_memory(community, author).tag_with("Boathouse", by: author)
    private_memory(community, author).tag_with("Secret Picnic", by: author)
    sign_in(member_in(community))

    get workspace_memory_tags_path(community, memory), headers: frame(memory)

    expect(parsed_page.at_css("turbo-frame#tags-on-memory [data-tag-name]").text).to eq("1998")
    expect(words_offered).to eq([ "Boathouse" ])
    expect(parsed_page.css("h1")).to be_empty
  end

  it "answers a tag past the allowance in the box, keeping the word typed" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    sign_in(author)
    allow(Rails.cache).to receive(:increment).and_call_original
    allow(Rails.cache).to receive(:increment).with(a_string_including("tags"), any_args).and_return(Workspaces::Memories::TagsController::TAGS_AT_A_TIME + 1)

    post workspace_memory_tags_path(community, memory), params: { tagging: { on: "memory", name: "Boathouse" } }, headers: frame(memory)

    expect(response).to have_http_status(:too_many_requests)
    expect(parsed_page.at_css("turbo-frame#tags-on-memory").text).to include(I18n.t("workspaces.memories.tags.create.rate_limited"))
    expect(parsed_page.at_css("input[name='tagging[name]']")["value"]).to eq("Boathouse")
    expect(Tag.count).to eq(0)
  end

  it "refuses a tag with no word in it, in the box" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    sign_in(author)

    post workspace_memory_tags_path(community, memory), params: { tagging: { on: "memory", name: " " } }, headers: frame(memory)

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("turbo-frame#tags-on-memory").text).to include(I18n.t("workspaces.memories.tags.create.choose_a_tag"))
  end

  it "offers Remove only on the tags the viewer may take off" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = community_memory(community, author)
    memory.tag_with("1998", by: author)
    memory.tag_with("Boathouse", by: viewer)
    sign_in(viewer)

    get workspace_memory_tags_path(community, memory), headers: frame(memory)

    removable = parsed_page.css("[data-tagging]").select { |row| row.at_css("button") }
    expect(removable.map { |row| row.at_css("[data-tag-name]").text }).to eq([ "Boathouse" ])
  end

  it "keeps the link to the Tags page on a memory folded behind a block, where a box would open unseen" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = community_memory(community, author)
    Block.create!(blocker: viewer, blocked: author, workspace: community)
    sign_in(viewer)

    get workspace_memory_path(community, memory)

    expect(parsed_page.at_css("a[href='#{workspace_memory_tags_path(community, memory)}']")["data-turbo-frame"]).to be_nil
  end
end
