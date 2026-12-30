require "rails_helper"

RSpec.describe "Tags on a memory's form", type: :request, community_members: true, taking_part: true do
  def form(**memory)
    { memory: { visibility: "community", person_ids: [ "" ], **memory, own_resources_attributes: { "0" => { kind: "written_reflection", words: "<p>Out on the ice.</p>" } } } }
  end

  it "saves a new memory with its tags, and offers them ticked to change" do
    community = lakeside
    sign_in(member_in(community))

    post workspace_memories_path(community), params: form(tag_others: "winter, crew")
    get edit_workspace_memory_path(community, Memory.sole)

    expect(Memory.sole.tags.map(&:name)).to contain_exactly("winter", "crew")
    expect(parsed_page.css("[data-memory-row=tags] input[type=checkbox][checked]").map { |box| box.ancestors("label").text.strip }).to contain_exactly("winter", "crew")
  end

  it "comes back open with what was typed when a tag is refused" do
    community = lakeside
    sign_in(member_in(community))

    post workspace_memories_path(community), params: form(tag_others: "a" * 61)

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-memory-row=tags] [data-faults]").text).to be_present
    expect(parsed_page.at_css("#memory_tag_others").to_h).to include("value" => "a" * 61, "aria-invalid" => "true")
    expect(parsed_page.css("a[href='#memory_tag_others']").size).to eq(1)
  end

  it "neither offers nor takes them from an author whose membership may no longer tag" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    community.memberships.find_by!(user: author).update!(preset: "reader")
    sign_in(author)

    get edit_workspace_memory_path(community, memory)
    expect(response).to have_http_status(:ok)
    expect(parsed_page.at_css("[data-memory-row=tags]")).to be_nil
    patch workspace_memory_path(community, memory), params: { memory: { title: "The pond", tag_others: "winter" } }

    expect(memory.reload).to have_attributes(title: "The pond", tags: [])
  end
end
