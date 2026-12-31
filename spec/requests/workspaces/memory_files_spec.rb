require "rails_helper"

# A file that is a part of its own, beside the words and the photos. See /docs/developer/memories.
RSpec.describe "A memory's files", :photos, type: :request, community_members: true, taking_part: true do
  def file_part(file, **node) = { kind: "file", words: file_node(file, **node) }

  def memory_holding(community, author, *parts)
    community.post_memory(author: author, visibility: "community", resources: [ { kind: "written_reflection", body: "The dock." }, *parts ]).tap(&:save!)
  end

  # Each selector's place in the order they first come up on the page.
  def order_on_page(*selectors)
    parsed_page.css(selectors.join(", ")).map { |node| selectors.index { |selector| node.matches?(selector) } }.uniq
  end

  it "shows a file under the words and the photos, with its caption, to whoever sees the memory" do
    community = lakeside
    ana = member_in(community)
    letter = uploaded_into(community, by: ana)
    photo = { kind: "photo", photo: jpeg_upload, alt_text: "The dock at dusk" }
    memory = memory_holding(community, ana, file_part(letter, caption: "The letter home."), photo)
    finish_preparing(letter)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    shown = "img[src='#{served_path(letter, size: StoredFile::DOCUMENT_SIZE)}']"
    expect(parsed_page.at_css(shown)).to be_present
    expect(parsed_page.at_css("main").text).to include("The letter home.")
    expect(order_on_page("[data-memory-words] p", "main img[alt='The dock at dusk']", shown).last).to eq(2)
  end

  it "shows a file with the reflection it came with" do
    community = lakeside
    ben = member_in(community)
    memory = memory_holding(community, member_in(community))
    letter = uploaded_into(community, by: ben)
    memory.resources.create!(contributor: ben, kind: "written_reflection", body: "I was there.")
    memory.resources.create!(contributor: ben, **file_part(letter))
    finish_preparing(letter)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(parsed_page.at_css("article img[src='#{served_path(letter, size: StoredFile::DOCUMENT_SIZE)}']")).to be_present
  end

  it "listens for a file still being prepared" do
    community = lakeside
    ana = member_in(community)
    memory = memory_holding(community, ana, file_part(uploaded_into(community, by: ana)))
    file = memory.resources.kind_file.sole
    sign_in(ana)

    get workspace_memory_path(community, memory)

    streams = parsed_page.css("turbo-cable-stream-source").map { |source| source["signed-stream-name"] }
    expect(streams).to include(Turbo::StreamsChannel.signed_stream_name(file))
  end

  it "says on the memory's card which files it holds, and nothing of them behind a content warning" do
    community = lakeside
    ana = member_in(community)
    open, covered = [ nil, "Hospital" ].map do |warning|
      memory_holding(community, ana, *Array.new(2) { file_part(uploaded_into(community, by: ana)).merge(content_warning: warning) })
    end
    sign_in(member_in(community))

    get workspace_path(community)

    said = [ open, covered ].map { |memory| parsed_page.at_css("[data-memory-card='#{memory.id}'] [data-memory-files]")&.text }
    expect(said).to eq([ I18n.t("memories.word_files.image", count: 2), nil ])
  end

  it "shows them in the gallery, the memory's own and its reflections', and none behind a content warning" do
    community = lakeside
    ana, ben = member_in(community), member_in(community)
    letter, covered, bens = [ ana, ana, ben ].map { |writer| uploaded_into(community, by: writer) }
    memory = memory_holding(community, ana, file_part(letter, alt: "The letter home"))
    memory_holding(community, ana, file_part(covered, alt: "The ward").merge(content_warning: "Hospital"))
    memory.resources.create!(contributor: ben, kind: "written_reflection", body: "I was there.")
    memory.resources.create!(contributor: ben, **file_part(bens, alt: "The envelope"))
    [ letter, covered, bens ].each { |file| finish_preparing(file) }
    sign_in(member_in(community))

    get workspace_gallery_path(community)

    expect(parsed_page.css("main img").map { |image| image["alt"] }).to eq([ "The letter home", "The envelope" ])
  end

  it "serves the file to nobody who can't see the memory" do
    community = lakeside
    ana = member_in(community)
    letter = uploaded_into(community, by: ana)
    memory = memory_holding(community, ana, file_part(letter))
    finish_preparing(letter)
    memory.update!(visibility: "only_me")
    sign_in(member_in(community))

    get served_path(letter)

    expect(response).to have_http_status(:not_found)
  end

  it "reads the files' words together, however many there are" do
    community = lakeside
    ana = member_in(community)
    one, four = [ 1, 4 ].map do |count|
      files = Array.new(count) { uploaded_into(community, by: ana) }
      memory_holding(community, ana, *files.map { |file| file_part(file) }).tap { files.each { |file| finish_preparing(file) } }
    end
    sign_in(ana)

    asked = [ one, four ].map { |memory| count_selects_touching(:action_text_rich_texts) { get workspace_memory_path(community, memory) } }

    expect(asked.last).to eq(asked.first)
  end
end
