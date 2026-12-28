require "rails_helper"

RSpec.describe "A memory's photos on its page", :photos, type: :request, community_members: true, taking_part: true do
  # What the page shows in order: "story" for the words, and each photo outside the viewer by its description.
  def order(within: "[data-memory-body]")
    shown = parsed_page.at_css(within)
    shown.css("dialog").remove
    shown.css(".prose[data-memory-words], img").map { |node| node.name == "img" ? node["alt"] : "story" }
  end

  def open_page(*descriptions, **attrs)
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ MemoryResource.new(kind: "written_reflection", body: "The regatta.", contributor: author) ])
    descriptions.each { |description| photo_on(memory, by: author, alt_text: description, **attrs) }
    yield memory, author if block_given?
    sign_in(member_in(community))
    get workspace_memory_path(community, memory)
  end

  it "stand together under the story, though one was added before it was written" do
    open_page("The pier", "The dock") do |memory, _author|
      # As when the words are written after the photos: the story's part is the newest.
      memory.resources.find(&:kind_written_reflection?).then { |words| MemoryResource.where(id: words.id).update_all(id: MemoryResource.maximum(:id) + 1) }
    end

    expect(order).to eq([ "story", "The pier", "The dock" ])
    expect(parsed_page.css("[data-photo-grid]").size).to eq(1)
  end

  it "keep a photo's tags for the viewer it opens in" do
    open_page("The pier") { |memory, author| memory.resources.find(&:kind_photo?).tag_with("Boathouse", by: author) }

    body = parsed_page.at_css("[data-memory-body]")
    expect(body.css("dialog").remove.text).to include("Boathouse")
    expect(body.text).not_to include("Boathouse")
  end

  it "give the caption under one that is alone" do
    open_page("The pier", body: "Flat calm")

    gallery = parsed_page.at_css("[data-photo-grid]")
    gallery.css("dialog").remove
    expect(gallery.text).to include("Flat calm")
  end

  it "show six and count the rest, which the viewer still goes through" do
    open_page(*(1..9).map { |n| "Photo #{n}" })

    buttons = parsed_page.css("[data-photo-viewer-index-param]")
    expect(buttons.size).to eq(6)
    expect(buttons.last.text.strip).to eq("+3")
    expect(parsed_page.css("[data-photo-viewer-target='slide']").size).to eq(9)
  end

  it "count nothing at six, where every one of them shows, and one at seven" do
    counts = [ 6, 7 ].map do |total|
      open_page(*(1..total).map { |n| "Photo #{n}" })
      parsed_page.css("[data-photo-viewer-index-param]").last.text.strip
    end

    expect(counts).to eq([ "", "+1" ])
  end

  it "leave one with a content warning of its own folded, after the rest" do
    open_page do |memory, author|
      photo_on(memory, by: author, alt_text: "The storm", content_warning: "Flooding")
      photo_on(memory, by: author, alt_text: "The pier")
    end

    expect(order).to eq([ "story", "The pier", "The storm" ])
    expect(parsed_page.at_css("details[data-content-warning] img")["alt"]).to eq("The storm")
  end

  it "stand the same way under a reflection" do
    open_page do |memory, _author|
      writer = member_in(memory.workspace)
      memory.add_reflection(by: writer, body: "I was there too.")
      [ "The pier", "The dock" ].each { |description| photo_on(memory, by: writer, alt_text: description) }
    end

    expect(order(within: "[data-reflection]")).to eq([ "story", "The pier", "The dock" ])
  end
end
