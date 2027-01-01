require "rails_helper"

# Tags on a photo or a file from "Add what you remember". /docs/developer/tags
RSpec.describe "Tags on a photo or file from a reflection's form", :photos, :word_files, type: :request, community_members: true, taking_part: true do
  def reflection_with_a_photo(memory, by:)
    memory.resources.create!(contributor: by, kind: "written_reflection", words: "<p>I was rowing that day.</p>")
    photo_on(memory, by: by, alt_text: "The pier")
  end

  def box_on(memory) = parsed_page.at_css("input[name$='[tag_words]']")

  it "tags what the writer adds" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    words = { kind: "written_reflection", words: "<p>I was rowing that day.</p>" }
    file = { **file_part(uploaded_into(community, by: writer)), tag_words: "Letters", tag_words_shown: "" }
    sign_in(writer)

    post workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: { "0" => words, "1" => file } } }

    tagging = memory.resources.kind_file.sole.taggings.sole
    expect([ tagging.tag.name, tagging.added_by ]).to eq([ "Letters", writer ])
  end

  it "fills the line with the writer's own tags, and leaves anyone else's alone" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    photo = reflection_with_a_photo(memory, by: writer)
    photo.tag_with("pier", by: writer)
    photo.tag_with("summer", by: memory.author)
    sign_in(writer)

    get edit_workspace_memory_reflection_path(community, memory)
    shown = box_on(memory)["value"]
    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: { "0" => { id: photo.id, tag_words: "", tag_words_shown: "pier, summer" } } } }

    expect(shown).to eq("pier")
    expect(photo.reload.tags.map(&:name)).to eq([ "summer" ])
  end

  it "reads the tags once, however many photos there are" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    reflection_with_a_photo(memory, by: writer).tag_with("pier", by: writer)
    sign_in(writer)
    read = -> { count_queries_touching(:taggings) { get edit_workspace_memory_reflection_path(community, memory) } }

    few = read.call
    2.times { photo_on(memory, by: writer, alt_text: "The dock").tag_with("dock", by: writer) }

    expect(read.call).to eq(few)
  end

  it "neither offers nor takes them when only the memory's author may tag" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    photo = reflection_with_a_photo(memory, by: writer)
    memory.update!(tag_rule: "author")
    sign_in(writer)

    get edit_workspace_memory_reflection_path(community, memory)
    expect(response).to have_http_status(:ok)
    expect(box_on(memory)).to be_nil
    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: { "0" => { id: photo.id, tag_words: "pier" } } } }

    expect(photo.reload.tags).to be_empty
  end
end
