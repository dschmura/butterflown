require "rails_helper"

RSpec.describe "Stored file serving headers", type: :request do
  include StoredFileFixtures

  def route(controller, action) = Struct.new(:defaults).new({ controller:, action: })

  def svg = %(<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>)

  def sandbox_policy = "sandbox; default-src 'none'; img-src data:; style-src 'unsafe-inline'"

  def serving_actions(routes = Rails.application.routes.routes)
    routes.filter_map do |route|
      controller = route.defaults[:controller].to_s
      serves = controller.match?(%r{\Astored_files(/|\z)}) || "#{controller.camelize}Controller".safe_constantize.try(:<=, StoredFilesController)
      "#{controller}##{route.defaults[:action]}" if serves
    end.uniq
  end

  # Each action gets its path and what it must do (a :page sends no stored bytes); a new action fails until it is classified.
  def classify(action, ready:, waiting:, svg:)
    case action
    when "stored_files#show" then [ stored_file_path(signed(ready)), :sends ]
    when "stored_files/originals#show" then [ stored_file_original_path(signed(ready)), :sends ]
    when "stored_files/previews#show" then [ stored_file_preview_path(signed(waiting)), svg ? :refuses_svg : :sends ]
    when "stored_files/details#show", "stored_files/details#update" then [ stored_file_details_path(signed(ready)), :page ]
    when "stored_files/posters#create" then [ stored_file_poster_path(signed(ready)), :takes_upload ]
    when "stored_files/captions#create" then [ stored_file_captions_path(signed(ready)), :takes_upload ]
    when "stored_files/captions#update", "stored_files/captions#destroy" then [ stored_file_caption_path(signed(ready), 0), :changes_a_child ]
    when "stored_files/transcripts#update" then [ stored_file_transcript_path(signed(ready)), :takes_text ]
    when "stored_files/uploads#update" then [ stored_file_upload_path, :takes_upload ]
    else raise "#{action} is a stored-file serving action no one has classified"
    end
  end

  def signed(stored_file) = stored_file.signed_id(purpose: :stored_file)

  def svg_file_typed(content_type)
    stored_file = ready_stored_file
    blob = stored_file.file.blob
    blob.update!(content_type:)
    blob.upload(StringIO.new(svg), identify: false)
    blob.save!
    stored_file.update_columns(original_content_type: content_type)
    sealed = StoredFile::Original.encrypt(svg, stored_file_id: stored_file.id)
    stored_file.original.blob.upload(StringIO.new(sealed))
    stored_file.original.blob.update!(checksum: OpenSSL::Digest::MD5.base64digest(sealed), byte_size: sealed.bytesize)
    stored_file
  end

  def waiting_upload(uploader, bytes) = create(:stored_file, state: "waiting", uploader:).seal_upload!(StringIO.new(bytes))

  def expect_sent(action)
    expect(response.body).to be_present, "#{action} sent no bytes"
    expect_sent_headers(action)
  end

  def expect_sent_headers(action)
    expect(response.headers["Content-Security-Policy"]).to eq(sandbox_policy), "#{action} sent bytes unsandboxed"
    expect(response.headers["X-Content-Type-Options"]).to eq("nosniff"), "#{action} sent bytes sniffable"
    expect(response.headers["Cache-Control"]).to include("no-store"), "#{action} skipped keep_private"
    expect(response.headers["Content-Disposition"]).to be_present, "#{action} sent bytes with no disposition"
  end

  def expect_other_shapes(action, path)
    head path
    expect_sent_headers("#{action} HEAD")
    get path, headers: { "Range" => "bytes=0-1,4-5" }
    expect(response.body).to be_present, "#{action} multi-range sent no bytes"
    expect_sent_headers("#{action} multi-range")
  end

  def expect_refused(action)
    expect(response).to have_http_status(:not_found), "#{action} did not refuse an SVG"
    expect(response.body).to be_empty
  end

  def request_each(ready:, waiting:, svg:, outcomes: %i[sends refuses_svg])
    serving_actions.filter_map do |action|
      path, outcome = classify(action, ready:, waiting:, svg:)
      next unless outcomes.include?(outcome)

      get path
      outcome == :sends ? expect_sent(action) : expect_refused(action)
      expect_other_shapes(action, path) if outcome == :sends
      [ action, outcome ]
    end
  end

  it "finds every serving action under the stored files routes" do
    expect(serving_actions).to contain_exactly("stored_files#show", "stored_files/originals#show", "stored_files/previews#show",
                                               "stored_files/details#show", "stored_files/details#update", "stored_files/posters#create",
                                               "stored_files/captions#create", "stored_files/captions#update", "stored_files/captions#destroy",
                                               "stored_files/transcripts#update", "stored_files/uploads#update")
  end

  it "answers each page action with a page, never stored bytes" do
    ready = ready_stored_file
    sign_in(ready.uploader)

    pages = serving_actions.filter_map do |action|
      path, outcome = classify(action, ready:, waiting: ready, svg: false)
      next unless outcome == :page

      action.end_with?("#update") ? patch(path) : get(path)
      expect(response.headers["Content-Disposition"]).to be_nil, "#{action} sent a stored file"
      expect(response.media_type).to eq("text/html").or(be_nil), "#{action} answered #{response.media_type}"
      [ action, response.status ]
    end

    expect(pages).to contain_exactly([ "stored_files/details#show", 200 ], [ "stored_files/details#update", 303 ])
  end

  it "refuses an action no one has classified" do
    expect { classify("stored_files/exports#show", ready: nil, waiting: nil, svg: true) }.to raise_error(/no one has classified/)
  end

  it "finds an action by its controller's name and by inheriting StoredFilesController" do
    stub_const("Reports::DownloadsController", Class.new(StoredFilesController))
    routes = [ route("stored_files/exports", "show"), route("reports/downloads", "show"), route("documents", "show") ]

    expect(serving_actions(routes)).to eq([ "stored_files/exports#show", "reports/downloads#show" ])
  end

  [ "image/svg+xml", "image/svg+xml; charset=utf-8", "IMAGE/SVG+XML", "", nil ].each do |declared|
    it "sandboxes, refuses sniffing of and names every byte of an SVG declared #{declared.inspect}" do
      ready = svg_file_typed(declared)
      sign_in(ready.uploader)

      results = request_each(ready:, waiting: ready, svg: true, outcomes: %i[sends])

      expect(results).not_to be_empty
    end
  end

  it "refuses an SVG upload as a preview, sending no bytes" do
    ready = ready_stored_file
    sign_in(ready.uploader)

    results = request_each(ready:, waiting: waiting_upload(ready.uploader, svg), svg: true, outcomes: %i[refuses_svg])

    expect(results).not_to be_empty
  end

  it "sandboxes and names the bytes of a raster preview, which the SVG upload never reaches" do
    ready = ready_stored_file
    sign_in(ready.uploader)

    results = request_each(ready:, waiting: waiting_upload(ready.uploader, fixture_bytes("gps.jpg")), svg: false)

    expect(results).to include([ "stored_files/previews#show", :sends ])
  end

  it "sandboxes, refuses sniffing of and names the bytes of one range of an SVG" do
    ready = svg_file_typed("image/svg+xml")
    sign_in(ready.uploader)

    get stored_file_path(signed(ready)), headers: { "Range" => "bytes=0-9" }

    expect(response).to have_http_status(:partial_content)
    expect(response.body).to eq(svg.byteslice(0, 10))
    expect_sent("a range of stored_files#show")
  end

  it "never shows an original inline" do
    ready = svg_file_typed("image/svg+xml")
    sign_in(ready.uploader)

    get classify("stored_files/originals#show", ready:, waiting: nil, svg: true).first

    expect(response.headers["Content-Disposition"]).to start_with("attachment")
  end
end
