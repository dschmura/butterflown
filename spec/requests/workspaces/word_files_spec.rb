require "rails_helper"

# Images, PDFs and audio in a memory's words: uploaded only by someone who may post there, kept only when the
# uploader is the one writing, and served only to people who can see the words, images with no location in them.
RSpec.describe "Files in a memory's words", :photos, type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  def upload(community, content_type:, byte_size: 1.megabyte, filename: "file")
    post workspace_word_uploads_path(community), params: { blob: { filename: filename, byte_size: byte_size,
      checksum: Digest::MD5.base64digest("a file"), content_type: content_type } }, as: :json
  end

  def attachment_of(blob, alt: nil)
    %(<action-text-attachment sgid="#{blob.attachable_sgid}" content-type="#{blob.content_type}"#{%( alt="#{alt}") if alt}></action-text-attachment>)
  end

  def memory_form(words, visibility: "community")
    { memory: { visibility: visibility, person_ids: [ "" ],
                own_resources_attributes: { "0" => { kind: "written_reflection", words: words } } } }
  end

  def posted_memory = Memory.unscoped.order(:id).last

  it "takes an image, a PDF and audio from someone who may post, at their sizes" do
    community = lakeside
    sign_in(member_in(community))

    accepted = [ [ "image/jpeg", 10.megabytes ], [ "application/pdf", 10.megabytes ], [ "audio/mpeg", 25.megabytes ] ].map do |type, size|
      upload(community, content_type: type, byte_size: size)
      response.status
    end

    expect(accepted).to eq([ 200, 200, 200 ])
    expect(response.parsed_body).to include("signed_id", "attachable_sgid")
  end

  it "refuses a file over its size, a type it doesn't take, and anyone who may not post or reflect" do
    community = lakeside
    sign_in(member_in(community))

    refused = [ [ "image/jpeg", 10.megabytes + 1 ], [ "audio/mpeg", 25.megabytes + 1 ], [ "text/html", 1.kilobyte ] ].map do |type, size|
      upload(community, content_type: type, byte_size: size)
      response.status
    end
    sign_in(member_in(community, preset: "reader"))
    upload(community, content_type: "image/jpeg")

    expect(refused).to eq([ 422, 422, 422 ])
    expect(response).not_to have_http_status(:ok)
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  it "marks each upload with who made it, whatever the browser sent" do
    community = lakeside
    ana = member_in(community)
    sign_in(ana)

    post workspace_word_uploads_path(community), params: { blob: { filename: "dock.jpg", byte_size: 100, checksum: Digest::MD5.base64digest("a file"),
      content_type: "image/jpeg", metadata: { WrittenWords::UPLOADED_BY => ana.id + 1 } } }, as: :json

    expect(ActiveStorage::Blob.last.metadata[WrittenWords::UPLOADED_BY]).to eq(ana.id)
  end

  it "keeps an image, a PDF and audio its writer uploaded, and shows them only through the community's own route" do
    community = lakeside
    ana = member_in(community)
    sign_in(ana)
    image = uploaded(by: ana)
    pdf = uploaded(by: ana, bytes: "%PDF-1.4\n%%EOF\n", content_type: "application/pdf", filename: "ana-ruiz-programme.pdf")
    audio = uploaded(by: ana, bytes: "ID3 audio", content_type: "audio/mpeg", filename: "ana-ruiz-song.mp3")

    post workspace_memories_path(community),
      params: memory_form("<p>The concert.</p>#{attachment_of(image, alt: 'Two canoes')}#{attachment_of(pdf)}#{attachment_of(audio)}")
    get workspace_memory_path(community, posted_memory)

    words = parsed_page.at_css("[data-memory-words]")
    expect(words.at_css("img")["src"]).to eq(workspace_word_file_path(community, image.signed_id))
    expect(words.at_css("img")["alt"]).to eq("Two canoes")
    expect(words.at_css("audio")["src"]).to eq(workspace_word_file_path(community, audio.signed_id))
    expect(words.at_css("a[href='#{workspace_word_file_path(community, pdf.signed_id)}']")).to be_present
    expect(words.text).not_to include("ana-ruiz")
    expect(posted_memory.resources.first.body).to eq("The concert.")
  end

  it "hands the edit form each saved image at the community's own route, which the stock routes would refuse" do
    community = lakeside
    ana = member_in(community)
    sign_in(ana)
    image = uploaded(by: ana)
    address = workspace_word_file_url(community, image.signed_id)

    post workspace_memories_path(community),
      params: memory_form("<p>The dock.</p>#{attachment_of(image).sub('<action-text-attachment', %(<action-text-attachment url="#{address}"))}")
    get edit_workspace_memory_path(community, posted_memory)

    editor = parsed_page.at_css("lexxy-editor[name$='[words]']")
    expect(Nokogiri::HTML5.fragment(editor["value"]).at_css("action-text-attachment")["url"]).to eq(address)
  end

  it "refuses a file the writer didn't upload, or one that never finished uploading, and keeps the words" do
    community = lakeside
    ana = member_in(community)
    ben = member_in(community)
    sign_in(ana)
    bens = uploaded(by: ben)
    unfinished = ActiveStorage::Blob.create_before_direct_upload!(filename: "x.jpg", byte_size: 10, checksum: Digest::MD5.base64digest("a file"),
      content_type: "image/jpeg", metadata: { WrittenWords::UPLOADED_BY => ana.id })
    photo = photo_on(community_memory(community, ana), by: ana).photo.blob

    statuses = [ bens, unfinished, photo ].map do |blob|
      post workspace_memories_path(community), params: memory_form("<p>The dock.</p>#{attachment_of(blob)}")
      response.status
    end

    expect(statuses).to eq([ 422, 422, 422 ])
    expect(parsed_page.text).to include(I18n.t("activerecord.errors.models.memory_resource.attributes.words.attachment"))
    expect(ActiveStorage::Attachment.where(name: "embeds")).to be_empty
  end

  it "still refuses an image, frame or embed written straight into the words" do
    community = lakeside
    sign_in(member_in(community))

    statuses = [ %(<img src="https://pictures.example/a.png">), %(<iframe src="https://example.org"></iframe>), %(<embed src="x">) ].map do |raw|
      post workspace_memories_path(community), params: memory_form("<p>Look.</p>#{raw}")
      response.status
    end

    expect(statuses).to eq([ 422, 422, 422 ])
  end

  it "serves an image to someone who can see the words, with no location in it and nothing kept by a cache" do
    community = lakeside
    ana = member_in(community)
    ben = member_in(community)
    image = uploaded(by: ana)
    sign_in(ana)
    post workspace_memories_path(community), params: memory_form("<p>The dock.</p>#{attachment_of(image)}")
    sign_in(ben)

    get workspace_word_file_path(community, image.signed_id)

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to start_with("image/")
    expect(embedded_location?(response.body)).to be(false)
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
  end

  it "serves a PDF as a download under a plain name, and audio to play" do
    community = lakeside
    ana = member_in(community)
    pdf = uploaded(by: ana, bytes: "%PDF-1.4\n%%EOF\n", content_type: "application/pdf", filename: "ana-ruiz-programme.pdf")
    audio = uploaded(by: ana, bytes: "ID3 audio", content_type: "audio/mpeg", filename: "ana-ruiz-song.mp3")
    sign_in(ana)
    post workspace_memories_path(community), params: memory_form("<p>The concert.</p>#{attachment_of(pdf)}#{attachment_of(audio)}")

    get workspace_word_file_path(community, pdf.signed_id)
    pdf_answer = [ response.media_type, response.headers["Content-Disposition"] ]
    get workspace_word_file_path(community, audio.signed_id)

    expect(pdf_answer.first).to eq("application/pdf")
    expect(pdf_answer.last).to start_with("attachment").and include("file.pdf")
    expect(pdf_answer.last).not_to include("ana-ruiz")
    expect([ response.media_type, response.body ]).to eq([ "audio/mpeg", "ID3 audio" ])
    expect(response.headers["Content-Disposition"]).to start_with("inline").and include("file.mp3")
  end

  def audio_in_words(community, ana, visibility: "community")
    audio = uploaded(by: ana, bytes: "ID3 audio", content_type: "audio/mpeg", filename: "ana-ruiz-song.mp3")
    sign_in(ana)
    post workspace_memories_path(community), params: memory_form("<p>The concert.</p>#{attachment_of(audio)}", visibility: visibility)
    audio
  end

  it "plays audio from any point: answers a byte range with that part alone, under the same plain name" do
    community = lakeside
    audio = audio_in_words(community, member_in(community))

    get workspace_word_file_path(community, audio.signed_id), headers: { "Range" => "bytes=0-2" }

    expect(response).to have_http_status(:partial_content)
    expect(response.body).to eq("ID3")
    expect(response.headers.to_h).to include("content-range" => "bytes 0-2/9", "accept-ranges" => "bytes", "content-length" => "3",
      "cache-control" => "private, no-store", "x-content-type-options" => "nosniff")
    expect(response.media_type).to eq("audio/mpeg")
    expect(response.headers["Content-Disposition"]).to start_with("inline").and include("file.mp3")
    expect(response.headers["Content-Disposition"]).not_to include("ana-ruiz")
  end

  it "answers a range with no end with the rest of the file" do
    community = lakeside
    audio = audio_in_words(community, member_in(community))

    get workspace_word_file_path(community, audio.signed_id), headers: { "Range" => "bytes=4-" }

    expect([ response.status, response.body, response.headers["Content-Range"] ]).to eq([ 206, "audio", "bytes 4-8/9" ])
  end

  it "says it answers ranges when it sends the whole file" do
    community = lakeside
    audio = audio_in_words(community, member_in(community))

    get workspace_word_file_path(community, audio.signed_id)

    expect([ response.status, response.body, response.headers["Accept-Ranges"] ]).to eq([ 200, "ID3 audio", "bytes" ])
  end

  it "refuses a range past the end, naming the file's size" do
    community = lakeside
    audio = audio_in_words(community, member_in(community))

    get workspace_word_file_path(community, audio.signed_id), headers: { "Range" => "bytes=20-30" }

    expect([ response.status, response.headers["Content-Range"] ]).to eq([ 416, "bytes */9" ])
  end

  it "sends the whole file when asked for several ranges at once" do
    community = lakeside
    audio = audio_in_words(community, member_in(community))

    get workspace_word_file_path(community, audio.signed_id), headers: { "Range" => "bytes=0-1,4-5" }

    expect([ response.status, response.body ]).to eq([ 200, "ID3 audio" ])
  end

  it "serves no range of a file to someone who can't see the words" do
    community = lakeside
    ben = member_in(community)
    audio = audio_in_words(community, member_in(community), visibility: "only_me")
    sign_in(ben)

    get workspace_word_file_path(community, audio.signed_id), headers: { "Range" => "bytes=0-2" }

    expect(response).to have_http_status(:not_found)
  end

  it "serves nothing to someone who can't see the words, or on Active Storage's own routes" do
    community = lakeside
    ana = member_in(community)
    ben = member_in(community)
    image = uploaded(by: ana)
    sign_in(ana)
    post workspace_memories_path(community), params: memory_form("<p>Mine.</p>#{attachment_of(image)}", visibility: "only_me")
    variation = ActiveStorage::Variation.encode(resize_to_limit: [ 8, 8 ])

    stock = [ rails_service_blob_path(image.signed_id, image.filename), rails_service_blob_proxy_path(image.signed_id, image.filename),
              rails_blob_representation_path(image.signed_id, variation, image.filename) ].map { |path| get(path).then { response.status } }
    sign_in(ben)
    get workspace_word_file_path(community, image.signed_id)

    expect(stock).to eq([ 404, 404, 404 ])
    expect(response).to have_http_status(:not_found)
  end

  it "serves an upload not yet in any words to its uploader alone, for the editor's preview" do
    community = lakeside
    ana = member_in(community)
    ben = member_in(community)
    image = uploaded(by: ana)

    sign_in(ana)
    get workspace_word_file_path(community, image.signed_id)
    own = response.status
    sign_in(ben)
    get workspace_word_file_path(community, image.signed_id)

    expect([ own, response.status ]).to eq([ 200, 404 ])
  end

  it "serves a file in flagged words to an admin handling the flag, though the memory isn't shared with them" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    image = uploaded(by: ana)
    sign_in(ana)
    post workspace_memories_path(community), params: { memory: { visibility: "specific_people", person_ids: [ ben.id ],
      own_resources_attributes: { "0" => { kind: "written_reflection", words: "<p>Hi.</p>#{attachment_of(image)}" } } } }
    flag_on(posted_memory.resources.first, by: ben).hide_now!(by: sam)

    sign_in(pat)
    get workspace_word_file_path(community, image.signed_id)

    expect(response).to have_http_status(:ok)
  end

  it "lets the files go with the words" do
    community = lakeside
    ana = member_in(community)
    image = uploaded(by: ana)
    sign_in(ana)
    post workspace_memories_path(community), params: memory_form("<p>The dock.</p>#{attachment_of(image)}")

    perform_enqueued_jobs { posted_memory.resources.first.destroy! }

    expect(ActiveStorage::Blob.exists?(image.id)).to be(false)
  end
end
