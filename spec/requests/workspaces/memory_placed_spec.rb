require "rails_helper"

# Photos and files standing inside the writing of a memory. See /docs/developer/memories.
RSpec.describe "What a memory's words place", :photos, type: :request, community_members: true, taking_part: true, word_files: true do
  def marker(part)
    ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: part.attachable_sgid, "content-type": WrittenWords::MARKER)
  end

  def write(memory, words) = memory.resources.kind_written_reflection.sole.update!(words: words)

  def read_by(person, memory)
    sign_in(person)
    get workspace_memory_path(memory.workspace, memory)
    parsed_page.at_css("[data-memory-body]").tap { |body| body.css("dialog").remove }
  end

  # The writing, and each photo by its description, in the order they stand.
  def order(body) = body.css("[data-memory-words], img").map { |node| node.name == "img" ? node["alt"] : node.css("p").map(&:text).join(" ") }

  it "stands where it is placed, once, with the photos left over after the writing" do
    community = lakeside
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: member_in(community))
    write(memory, "<p>One.</p><p>Two.</p>#{marker(photo_described(memory, "The dock"))}<p>Three.</p>")

    body = read_by(member_in(community), memory)

    expect(order(body)).to eq([ "One. Two.", "The dock", "Three.", "The pier", "The lake" ])
  end

  it "opens in the one viewer, counted in the order shown" do
    community = lakeside
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: member_in(community))
    photo_described(memory, "The lake").update!(cover: true)
    write(memory, "<p>One.</p>#{marker(photo_described(memory, "The dock"))}")
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    slides = parsed_page.css("[data-photo-viewer-target='slide'] img").map { |image| image["alt"] }
    pressed = parsed_page.css("[data-photo-viewer-index-param]").map { |button| [ button.at_css("img")["alt"], button["data-photo-viewer-index-param"].to_i ] }
    expect(slides).to eq([ "The lake", "The dock", "The pier" ])
    expect(pressed).to eq(slides.each_with_index.to_a)
  end

  it "shows a cover that is also placed only where it is placed" do
    community = lakeside
    memory = memory_with("The dock", community: community, author: member_in(community))
    photo_described(memory, "The dock").update!(cover: true)
    write(memory, "<p>One.</p><p>#{marker(photo_described(memory, "The dock"))}</p><p>Two.</p>")

    body = read_by(member_in(community), memory)

    expect(order(body)).to eq([ "One.", "The dock", "Two." ])
    expect(body.at_css("[data-memory-cover]")).to be_nil
  end

  it "shows a placed file with its caption, whole beside a list it was placed in" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)
    file = memory.resources.create!(contributor: ana, **file_part(uploaded_into(community, by: ana), caption: "The letter home."))
    write(memory, "<ol><li>One.</li><li>Two.#{marker(file)}</li><li>Three.</li></ol><p>Four.</p>")

    body = read_by(member_in(community), memory)

    expect(body.text.squish.scan("The letter home.").size).to eq(1)
    expect(body.at_css("ol").css("li").map(&:text)).to eq([ "One.", "Two.", "Three." ])
    expect(body.text.squish).to match(/Three\. .*The letter home\..* Four\./)
  end

  it "keeps what is placed behind the words' own content warning" do
    community = lakeside
    memory = memory_with("The dock", community: community, author: member_in(community))
    write(memory, "<p>One.</p>#{marker(photo_described(memory, "The dock"))}")
    memory.resources.kind_written_reflection.sole.update!(content_warning: "Flooding")

    body = read_by(member_in(community), memory)

    expect(body.css("img").map { |image| image.ancestors("[data-content-warning]").size }).to eq([ 1 ])
  end

  it "keeps a placed photo with a content warning of its own behind it, under the writing" do
    community = lakeside
    memory = memory_with("The storm", community: community, author: member_in(community))
    write(memory, "<p>One.</p>#{marker(photo_described(memory, "The storm"))}<p>Two.</p>")
    photo_described(memory, "The storm").update!(content_warning: "Flooding")

    body = read_by(member_in(community), memory)

    expect(order(body)).to eq([ "One. Two.", "The storm" ])
    expect(body.at_css("[data-content-warning] img")).to be_present
  end

  it "says nothing of a photo that is hidden, or gone" do
    community = lakeside
    memory = memory_with("The dock", "The pier", community: community, author: member_in(community))
    write(memory, "<p>One.</p>#{marker(photo_described(memory, "The dock"))}#{marker(photo_described(memory, "The pier"))}<p>Two.</p>")
    photo_described(memory, "The dock").update_columns(hidden_at: Time.current)
    photo_described(memory, "The pier").destroy!

    body = read_by(member_in(community), memory)

    expect(order(body)).to eq([ "One. Two." ])
  end
end
