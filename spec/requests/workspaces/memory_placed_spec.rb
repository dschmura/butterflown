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

    expect(body.css("figcaption").map { |caption| caption.text.squish }).to eq([ "The letter home." ])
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
    expect(response.body).not_to include(WrittenWords::MARKER)
  end

  it "closes up around one that is hidden, beside one that is shown" do
    community = lakeside
    memory = memory_with("The dock", "The pier", community: community, author: member_in(community))
    write(memory, "<p>One.</p>#{marker(photo_described(memory, "The dock"))}<p>Two.</p>#{marker(photo_described(memory, "The pier"))}")
    photo_described(memory, "The dock").update_columns(hidden_at: Time.current)

    body = read_by(member_in(community), memory)

    expect(order(body)).to eq([ "One. Two.", "The pier" ])
    expect(response.body).not_to include(WrittenWords::MARKER)
  end

  def marker_for(key) = %(<action-text-attachment sgid="new-#{key}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>)

  it "places a photo and a file sent with the words of a new memory" do
    community = lakeside
    ana = member_in(community)
    words = "<p>One.</p>#{marker_for("b")}<p>Two.</p>#{marker_for("a")}#{marker_for("never-sent")}"
    sign_in(ana)

    post workspace_memories_path(community), params: { memory: { visibility: "only_me", own_resources_attributes: {
      "0" => { kind: "written_reflection", words: words },
      "1" => { kind: "photo", photo: jpeg_upload, alt_text: "The dock", place_key: "a" },
      "2" => { place_key: "b", **file_part(uploaded_into(community, by: ana)) }
    } } }

    parts = Memory.sole.resources
    expect(parts.kind_written_reflection.sole.placed_ids).to eq([ parts.kind_file.sole.id, parts.kind_photo.sole.id ])
    expect(parts.kind_written_reflection.sole.words.body.to_html).not_to include("new-")
  end

  it "places a photo added to a saved memory, beside one already there" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The pier", community: community, author: ana)
    pier, story = photo_described(memory, "The pier"), memory.resources.kind_written_reflection.sole
    sign_in(ana)

    patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: {
      "0" => { id: story.id, words: "<p>One.</p>#{marker_for("1")}#{marker(pier)}" },
      "1" => { kind: "photo", photo: jpeg_upload, alt_text: "The dock", place_key: "1" }
    } } }

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(MemoryResource.find(story.id).placed_ids).to eq([ photo_described(memory, "The dock").id, pier.id ])
  end

  it "saves a memory whose words only place its photo" do
    community = lakeside
    sign_in(member_in(community))

    post workspace_memories_path(community), params: { memory: { visibility: "only_me", own_resources_attributes: {
      "0" => { kind: "written_reflection", words: marker_for("a") },
      "1" => { kind: "photo", photo: jpeg_upload, alt_text: "The dock", place_key: "a" }
    } } }

    expect(response).to redirect_to(workspace_memory_path(community, Memory.sole))
    expect(Memory.sole.resources.kind_written_reflection.sole.placed_ids.size).to eq(1)
  end

  it "saves again with a photo and a file already placed, as its form sends them" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", community: community, author: ana)
    photo, story = photo_described(memory, "The dock"), memory.resources.kind_written_reflection.sole
    file = memory.resources.create!(contributor: ana, **file_part(uploaded_into(community, by: ana), caption: "The letter home."))
    sign_in(ana)

    patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: {
      "0" => { id: story.id, words: "<p>One.</p>#{marker(file)}#{marker(photo)}" },
      "1" => { id: photo.id, alt_text: "The dock" },
      "2" => { id: file.id, words: file.words.body.to_html }
    } } }

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(MemoryResource.find(story.id).placed_ids).to eq([ file.id, photo.id ])
  end

  # What the text box is given for each marker in the words, by the marker.
  def drawn_in_the_text_box
    value = Nokogiri::HTML5(response.body).at_css("lexxy-editor[data-memory-words]")["value"]
    Nokogiri::HTML5.fragment(value).css("action-text-attachment").to_h { |node| [ node["sgid"], Nokogiri::HTML5.fragment(node["content"].to_s) ] }
  end

  it "shows its author each one in the text box, by picture and name" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", community: community, author: ana)
    photo = photo_described(memory, "The dock")
    file = memory.resources.create!(contributor: ana, **file_part(uploaded_into(community, by: ana), caption: "The letter home."))
    write(memory, "<p>One.</p>#{marker(photo)}#{marker(file)}")
    sign_in(ana)

    get edit_workspace_memory_path(community, memory)

    drawn = drawn_in_the_text_box
    expect(drawn[photo.attachable_sgid].text.squish).to eq("The dock")
    expect(drawn[photo.attachable_sgid].at_css("img")["src"]).to eq(memory_photo_path(photo, size: "small"))
    expect(drawn[file.attachable_sgid].text.squish).to eq("The letter home.")
  end

  it "keeps one in the text box after a save that didn't go through, and nothing of one since removed" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", "The pier", community: community, author: ana)
    dock, pier, story = photo_described(memory, "The dock"), photo_described(memory, "The pier"), memory.resources.kind_written_reflection.sole
    write(memory, "<p>One.</p>#{marker(dock)}#{marker(pier)}")
    pier.destroy!
    sign_in(ana)

    patch workspace_memory_path(community, memory), params: { memory: { title: "a" * 500, own_resources_attributes: {
      "0" => { id: story.id, words: "<p>One.</p>#{marker(dock)}#{marker(pier)}#{marker_for("5")}" } } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(drawn_in_the_text_box.transform_values { |drawn| drawn.text.squish }).to match(dock.attachable_sgid => "The dock", "new-5" => be_present)
  end

  it "shows a photo sent with a reflection where its words place it, and keeps the place when it is changed" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    ben = member_in(community)
    sign_in(ben)

    post workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: {
      "0" => { kind: "written_reflection", words: "<p>I steered.</p>#{marker_for("1")}<p>Badly.</p>" },
      "1" => { kind: "photo", photo: jpeg_upload, alt_text: "The dock", place_key: "1" },
      "2" => { kind: "photo", photo: jpeg_upload, alt_text: "The pier", place_key: "2" }
    } } }

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    story = memory.resources.kind_written_reflection.find_by(contributor: ben)
    get workspace_memory_path(community, memory)
    shown = parsed_page.at_css("[data-reflection='#{story.id}']").tap { |body| body.css("dialog").remove }
    expect(order(shown).compact_blank).to eq([ "I steered.", "The dock", "Badly.", "The pier" ])
    get edit_workspace_memory_reflection_path(community, memory)
    expect(drawn_in_the_text_box.values.sole.text.squish).to eq("The dock")
  end

  it "belongs to a memory's writing alone: a document takes none, and draws none for anyone else" do
    community = lakeside
    ana = member_in(community)
    photo = photo_on(community_memory(community, ana), by: ana, alt_text: "The dock")
    project = create(:project)
    document = create(:resource, project:, resourceable: create(:document))
    sign_in(project.created_by)

    patch workspace_project_resource_path(project.workspace, project, document),
          params: { resource: { title: "Notes" }, document: { body: "<p>One.</p>#{marker(photo)}" } }
    expect(document.reload.resourceable.body.body.to_html).to eq("<p>One.</p>")
    patch workspace_project_resource_path(project.workspace, project, document),
          params: { resource: { title: "" }, document: { body: "<p>One.</p>#{marker(photo)}" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).not_to include("The dock")
    document.resourceable.update!(body: marker(photo))
    get edit_workspace_project_resource_path(project.workspace, project, document)
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("The dock")
  end
end
