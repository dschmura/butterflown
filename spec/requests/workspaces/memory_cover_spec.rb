require "rails_helper"

RSpec.describe "A memory's cover photo", :photos, type: :request, community_members: true, taking_part: true do
  def order
    body = parsed_page.at_css("[data-memory-body]")
    body.css("dialog").remove
    body.css(".prose[data-memory-words], img").map { |node| node.name == "img" ? node["alt"] : "story" }
  end

  def memory_with(*descriptions, community:, author:)
    community_memory(community, author).tap { |memory| descriptions.each { |description| photo_on(memory, by: author, alt_text: description) } }
  end

  def photo(memory, description) = memory.resources.reload.find { |part| part.alt_text == description }

  def save_photos(memory, attributes)
    patch workspace_memory_path(memory.workspace, memory), params: { memory: { own_resources_attributes: attributes } }
  end

  it "stands above the story, and the rest stay under it in the same viewer" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    photo(memory, "The dock").update!(cover: true, body: "Flat calm")
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    slides = parsed_page.css("[data-photo-viewer-target='slide'] img").map { |image| image["alt"] }
    expect(slides).to eq([ "The dock", "The pier", "The lake" ])
    expect(parsed_page.css("[data-photo-grid]").size).to eq(1)
    expect(parsed_page.at_css("[data-memory-cover]").text).to include("Flat calm")
    expect(order).to eq([ "The dock", "story", "The pier", "The lake" ])
  end

  it "is one its author chooses, in place of the one before" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", community: community, author: author)
    photo(memory, "The dock").update!(cover: true)
    sign_in(author)

    save_photos(memory, "0" => { id: photo(memory, "The pier").id, cover: "1" })

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(memory.resources.reload.select(&:cover?).map(&:alt_text)).to eq([ "The pier" ])
  end

  it "can be none again" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    photo(memory, "The pier").update!(cover: true)
    sign_in(author)

    save_photos(memory, "0" => { id: photo(memory, "The pier").id, cover: "0" })

    expect(memory.resources.reload.select(&:cover?)).to be_empty
  end

  it "never stands above the story from behind a content warning of its own" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The storm", community: community, author: author)
    photo(memory, "The storm").update!(cover: true, content_warning: "Flooding")
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(parsed_page.at_css("[data-memory-cover]")).to be_nil
    expect(order).to eq([ "story", "The storm" ])
  end

  it "is a photo, never the words" do
    community = lakeside
    memory = community_memory(community, member_in(community))

    words = memory.resources.sole
    words.cover = true

    expect(words).not_to be_valid
    expect(words.errors).to be_added(:cover, :photos_only)
  end
end
