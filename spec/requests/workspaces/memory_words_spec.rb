require "rails_helper"

# A memory's words are rich text with nothing in them but words: no upload reaches them, from the editor or from a
# hand-built request, and what is kept is only the editor's own formats.
RSpec.describe "A memory's words", :photos, type: :request, community_members: true, taking_part: true do
  def memory_form(words)
    { memory: { visibility: "community", person_ids: [ "" ],
                own_resources_attributes: { "0" => { kind: "written_reflection", words: words } } } }
  end

  # A blob made the way the editor would make one, through the app's own direct-upload endpoint.
  def uploaded_blob
    bytes = jpeg_with_location
    post rails_direct_uploads_path, params: { blob: { filename: "dock.jpg", byte_size: bytes.bytesize,
      checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "image/jpeg" } }, as: :json
    expect(response).to have_http_status(:ok)
    ActiveStorage::Blob.find_signed!(response.parsed_body["signed_id"])
  end

  def attachment_of(blob)
    %(<action-text-attachment sgid="#{blob.attachable_sgid}" content-type="image/jpeg"></action-text-attachment>)
  end

  it "gives the editor nowhere to upload to: no direct-upload or blob address, and the memory preset" do
    community = lakeside
    author = member_in(community)

    sign_in(author)

    get new_workspace_memory_path(community)

    editor = parsed_page.at_css("lexxy-editor[name='memory[own_resources_attributes][0][words]']")
    expect(editor["preset"]).to eq("memory")
    expect(editor.attributes.keys.grep(/upload|blob|attachment/)).to be_empty
    expect(editor.at_css("[name='upload'], input[type=file]")).to be_nil
  end

  it "refuses a hand-built attachment of a blob the member uploaded, and keeps nothing of it" do
    community = lakeside
    author = member_in(community)

    sign_in(author)
    blob = uploaded_blob

    expect {
      post workspace_memories_path(community), params: memory_form("<p>The dock.</p>#{attachment_of(blob)}")
    }.not_to change { [ Memory.unscoped.count, ActionText::RichText.count, ActiveStorage::Attachment.count ] }

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.text).to include(I18n.t("activerecord.errors.models.memory_resource.attributes.words.attachment"))
    expect(blob.reload.attachments).to be_empty
  end

  it "refuses a remote image, on a new memory and on an edit that leaves the kept words as they were" do
    community = lakeside
    author = member_in(community)

    memory = community_memory(community, author, body: "The regatta.")
    sign_in(author)

    post workspace_memories_path(community), params: memory_form(%(<p>Look.</p><img src="https://pictures.example/a.png">))
    expect(response).to have_http_status(:unprocessable_content)
    words = memory.resources.find_by(kind: "written_reflection")
    patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: {
      "0" => { id: words.id, words: %(<p>Look.</p><figure><img src="https://pictures.example/a.png"></figure>) } } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(words.reload.words.to_plain_text).to eq("The regatta.")
  end

  it "takes no plain body for written words, so it can neither replace them nor hide their refusal" do
    community = lakeside
    author = member_in(community)

    memory = community_memory(community, author, body: "The regatta.")
    words = memory.resources.find_by(kind: "written_reflection")
    sign_in(author)

    post workspace_memories_path(community), params: { memory: { visibility: "only_me", person_ids: [ "" ], own_resources_attributes: {
      "0" => { kind: "written_reflection", words: %(<p>Look.</p><img src="https://pictures.example/a.png">), body: "Plain instead." } } } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.text).to include(I18n.t("activerecord.errors.models.memory_resource.attributes.words.attachment"))
    patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: { "0" => { id: words.id, body: "Swapped in." } } } }

    expect(words.reload.words.to_plain_text).to eq("The regatta.")
    expect(words.read_attribute(:body)).to be_nil
  end

  it "refuses an attachment in a reflection's words too" do
    community = lakeside
    author = member_in(community)

    memory = community_memory(community, author)
    writer = member_in(community)
    sign_in(writer)
    blob = uploaded_blob

    post workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: {
      "0" => { kind: "written_reflection", words: "<p>I steered.</p>#{attachment_of(blob)}" } } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(memory.resources.where(contributor: writer)).to be_empty
    expect(blob.reload.attachments).to be_empty
  end

  it "reads as plain words wherever words are excerpted: the feed, the read-more label, the follow picker, the removal request" do
    community = lakeside
    author = member_in(community)

    memory = community_memory(community, author, body: "unused")
    memory.resources.first.update!(words: "<p><strong>The</strong> regatta &amp; the <em>oars</em>.</p>")
    sign_in(author)

    get workspace_path(community)
    feed = parsed_page.at_css("main")
    expect(feed.text).to include("The regatta & the oars.")
    expect(feed.css(".sr-only").map(&:text).join).to include("The regatta & the oars.")
    expect(response.body).not_to include("&lt;strong&gt;", "&lt;p&gt;", "&amp;amp;")
    expect(feed.css("strong, em").map(&:text)).not_to include("The", "oars")
    get new_workspace_memory_path(community)

    expect(parsed_page.css("select[name='memory[follows_memory_id]'] option").map(&:text).join).to include("The regatta & the oars.")
    sign_in(member_in(community))
    get new_workspace_removal_request_path(community, memory_id: memory.id)
    expect(parsed_page.text).to include("The regatta & the oars.")
    expect(response.body).not_to include("&amp;amp;")
  end

  it "keeps the editor's formats and nothing else, and opens links without a referrer" do
    community = lakeside
    author = member_in(community)

    sign_in(author)

    post workspace_memories_path(community), params: memory_form(
      %(<h1 onclick="steal()">The <b>regatta</b></h1><script>steal()</script><ul><li><i>Oars</i></li></ul>) +
      %(<p><a href="javascript:steal()">bad</a> <a href="https://club.example/" target="_blank">good</a></p>)
    )
    memory = Memory.unscoped.order(:id).last
    get workspace_memory_path(community, memory)

    words = parsed_page.at_css("[data-memory-words]")
    expect(words.css("strong").map(&:text)).to eq([ "regatta" ])
    expect(words.css("ul li em").map(&:text)).to eq([ "Oars" ])
    expect(words.css("h1, script, [onclick], [target]")).to be_empty
    expect(words.text).to include("bad good")
    expect(words.css("a").map { |link| [ link.text, link["href"], link["rel"] ] })
      .to eq([ [ "good", "https://club.example/", "nofollow noopener noreferrer ugc" ] ])
  end
end
