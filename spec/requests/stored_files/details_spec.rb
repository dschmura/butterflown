require "rails_helper"

RSpec.describe "A stored file's details", type: :request do
  include StoredFileFixtures

  def details = { "taken_at" => "2026-05-04T10:20:30+02:00", "gps_latitude" => 51.5, "alt" => "A lighthouse at dusk" }

  def owned_file(uploader: create(:user)) = create(:stored_file, uploader:, state: "ready", details:)

  def details_path_for(stored_file) = stored_file_details_path(stored_file.signed_id(purpose: :stored_file))

  def workspace_logo(uploader: nil)
    workspace = create(:workspace)
    create(:stored_file, holder: workspace, workspace:, uploader:, state: "ready", details:)
  end

  def reader_of(stored_file)
    reader = add_member(stored_file.workspace).user
    expect(stored_file.visible_to?(reader)).to be(true)
    reader
  end

  describe "GET /files/:id/details" do
    it "shows the owner each detail the file records, hidden, and the description field" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(response).to have_http_status(:ok)
      rows = Nokogiri::HTML(response.body).css("tbody tr").map { |row| row.at_css("th").text.strip }
      expect(rows).to eq(%w[taken_at gps_latitude alt].map { |field| I18n.t("stored_files.details.fields.#{field}") })
      expect(response.body).to include(I18n.t("stored_files.details.show.hidden")).and include(I18n.t("stored_files.details.show.description.label"))
    end

    it "names the file by its description in the page title and heading, and shows the date taken as a time" do
      stored_file = owned_file
      stored_file.update!(description: "A lighthouse at dusk")
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      title = I18n.t("stored_files.details.show.title_named", name: "A lighthouse at dusk")
      expect(Nokogiri::HTML(response.body).at_css("title").text).to start_with(title)
      expect(Nokogiri::HTML(response.body).at_css("h1").text.squish).to eq(title)
      expect(Nokogiri::HTML(response.body).at_css("tbody time")["datetime"]).to eq("2026-05-04")
    end

    it "shortens a long description to the same short name in the page title and the heading" do
      stored_file = owned_file
      words = ("A lighthouse on a grey shore at dusk, " * 10).strip
      stored_file.update!(description: words)
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      page = Nokogiri::HTML(response.body)
      heading = page.at_css("h1").text.squish
      expect(heading.length).to be <= 120
      expect(heading).to end_with("…”").and start_with("Details of “A lighthouse on a grey shore")
      expect(page.at_css("title").text).to start_with(heading)
    end

    it "names an undescribed file by its kind" do
      stored_file = create(:stored_file, kind: "pdf", state: "ready", details: {})
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(Nokogiri::HTML(response.body).at_css("h1").text.squish).to eq(I18n.t("stored_files.details.show.title_pdf"))
    end

    it "shows a ready image's small copy, and links back to the document holding it" do
      project = create(:project)
      resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
      stored_file = create(:stored_file, holder: resource.resourceable, workspace: project.workspace, uploader: project.created_by, state: "ready", details:)
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(Nokogiri::HTML(response.body).at_css("main img")["src"]).to eq(stored_file_path(stored_file.signed_id(purpose: :stored_file), size: StoredFile::SIZES.first))
      back = Nokogiri::HTML(response.body).at_css("a[href='#{workspace_project_resource_path(project.workspace, project, resource)}']")
      expect(back.text.squish).to eq(I18n.t("stored_files.details.show.back"))
    end

    it "names an undescribed recording by its kind" do
      stored_file = create(:stored_file, kind: "audio", state: "ready", details: {})
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(Nokogiri::HTML(response.body).at_css("h1").text.squish).to eq(I18n.t("stored_files.details.show.title_audio"))
    end

    it "names an undescribed video by its kind" do
      stored_file = create(:stored_file, kind: "video", state: "ready", details: {})
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(Nokogiri::HTML(response.body).at_css("h1").text.squish).to eq(I18n.t("stored_files.details.show.title_video"))
    end

    it "shows a ready recording as a named player that loads nothing until pressed, never as an image" do
      stored_file = create(:stored_file, kind: "audio", state: "ready", details: { "duration" => 3 })
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      main = Nokogiri::HTML(response.body).at_css("main")
      expect(main.at_css("img")).to be_nil
      player = main.at_css("audio[controls]")
      expect(player.attributes.transform_values(&:value).slice("preload", "src", "aria-label"))
        .to eq("preload" => "none", "src" => stored_file_path(stored_file.signed_id(purpose: :stored_file)), "aria-label" => I18n.t("stored_files.details.show.preview_audio"))
      expect(player.attributes.keys).not_to include("autoplay", "loop")
    end

    it "shows a ready video as a named player with its poster, inline and loading nothing until pressed, never as an image" do
      stored_file = create(:stored_file, kind: "video", state: "ready", details: { "duration" => 3 }, width: 64, height: 36)
      poster = ready_stored_file(parent: stored_file, workspace: stored_file.workspace, uploader: stored_file.uploader, slot: "poster")
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      main = Nokogiri::HTML(response.body).at_css("main")
      expect(main.at_css("img")).to be_nil
      player = main.at_css("video[controls][playsinline]")
      expect(player.attributes.transform_values(&:value).slice("preload", "src", "poster", "aria-label", "width", "height"))
        .to eq("preload" => "none", "src" => stored_file_path(stored_file.signed_id(purpose: :stored_file)),
               "poster" => stored_file_path(poster.signed_id(purpose: :stored_file), size: StoredFile::DOCUMENT_SIZE),
               "aria-label" => I18n.t("stored_files.details.show.preview_video"), "width" => "64", "height" => "36")
      expect(player.attributes.keys).not_to include("autoplay", "loop", "muted")
    end

    it "shows no preview of a video still being prepared, since nothing is served for it yet" do
      stored_file = create(:stored_file, kind: "video", state: "processing", details: { "duration" => 3 })
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(Nokogiri::HTML(response.body).at_css("main img, main audio, main video")).to be_nil
    end

    it "leaves out a stored date taken no calendar holds, rather than failing" do
      stored_file = create(:stored_file, state: "ready", details: { "taken_at" => "0000-00-00T00:00:00", "gps_latitude" => 51.5 })
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).css("tbody th").map { it.text.strip }).to eq([ I18n.t("stored_files.details.fields.gps_latitude") ])
    end

    it "shows a recording's chapters by their start on the clock and their title" do
      stored_file = create(:stored_file, uploader: create(:user), state: "ready", kind: "video",
                                         details: { "chapters" => [ { "start" => 0.0, "title" => "Opening" }, { "start" => 75.5 } ] })
      sign_in(stored_file.uploader)

      get details_path_for(stored_file)

      row = Nokogiri::HTML(response.body).css("tbody tr").find { it.at_css("th").text.strip == I18n.t("stored_files.details.fields.chapters") }
      expect(row.css("td").first.text.strip).to eq("0:00 Opening, 1:15")
    end

    it "is not found for a reader who may see the file" do
      logo = workspace_logo(uploader: create(:user))
      sign_in(reader_of(logo))

      get details_path_for(logo)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for a member who may not see the file" do
      workspace = create(:workspace)
      uploader = add_member(workspace).user
      stored_file = owned_file(uploader:)
      sign_in(add_member(workspace).user)

      get details_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for anyone when the file was re-homed and has no uploader" do
      logo = workspace_logo
      sign_in(reader_of(logo))

      get details_path_for(logo)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for an id that was not signed for a stored file" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      get stored_file_details_path(stored_file.signed_id(purpose: :something_else))

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /files/:id/details" do
    it "is not found for a reader, and shows nothing" do
      logo = workspace_logo(uploader: create(:user))
      sign_in(reader_of(logo))

      patch details_path_for(logo), params: { detail: "taken_at", shown: "true" }

      expect(response).to have_http_status(:not_found)
      expect(logo.reload.shown_details).to be_empty
    end

    it "is not found for a member who may not see the file, and keeps its description" do
      workspace = create(:workspace)
      stored_file = owned_file(uploader: add_member(workspace).user)
      sign_in(add_member(workspace).user)

      patch details_path_for(stored_file), params: { stored_file: { description: "Changed" } }

      expect(response).to have_http_status(:not_found)
      expect(stored_file.reload.description).to be_nil
    end

    it "shows a detail the file has, and goes back to the page" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { detail: "taken_at", shown: "true" }

      expect(response).to redirect_to(details_path_for(stored_file))
      expect(stored_file.reload.shown_details_hash).to eq("taken_at" => "2026-05-04T10:20:30+02:00")
    end

    it "hides a detail that was shown" do
      stored_file = owned_file
      stored_file.show_detail!("gps_latitude", by: stored_file.uploader)
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { detail: "gps_latitude", shown: "false" }

      expect(stored_file.reload.shown_details).to be_empty
    end

    it "ignores a detail the file does not have, without an error" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { detail: "author", shown: "true" }

      expect(response).to redirect_to(details_path_for(stored_file))
      expect(stored_file.reload.shown_details).to be_empty
      follow_redirect!
      expect(response.parsed_body.text).not_to include(*I18n.t("stored_files.details.update").values)
    end

    it "ignores a name that is no detail at all, without an error" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { detail: "camera_serial", shown: "true" }

      expect(response).to redirect_to(details_path_for(stored_file))
      expect(stored_file.reload.shown_details).to be_empty
    end

    it "ignores a stored key that is no detail at all, without an error" do
      stored_file = create(:stored_file, state: "ready", details: { "camera_serial" => "X1" })
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { detail: "camera_serial", shown: "true" }

      expect(response).to redirect_to(details_path_for(stored_file))
      expect(stored_file.reload.shown_details).to be_empty
    end

    it "saves the description" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { stored_file: { description: "A red lighthouse on a grey shore" } }

      expect(response).to redirect_to(details_path_for(stored_file))
      expect(stored_file.reload.description).to eq("A red lighthouse on a grey shore")
    end

    it "strips bidirectional controls from the description and caps its length" do
      stored_file = owned_file
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { stored_file: { description: "Shore‮line#{"x" * 3_000}" } }

      expect(stored_file.reload.description).to start_with("Shore line").and have_attributes(length: StoredFile::Details::TEXT_LIMIT)
    end

    it "clears the description when it is saved empty" do
      stored_file = owned_file
      stored_file.update!(description: "Old words")
      sign_in(stored_file.uploader)

      patch details_path_for(stored_file), params: { stored_file: { description: "   " } }

      expect(stored_file.reload.description).to be_nil
    end
  end

  describe "the owner's picks" do
    def streams = [ { "kind" => "video", "track" => 0 }, { "kind" => "audio", "track" => 0, "language" => "eng", "channels" => 2 }, { "kind" => "audio", "track" => 1, "channels" => 1 } ]

    def sealed(stored_file)
      stored_file.original.attach(io: StringIO.new("sealed"), filename: "original", content_type: "application/octet-stream")
      stored_file
    end

    # Video is off unless the app turns it on, and a pick on a type turned off is refused.
    def ready_video(uploader: create(:user), streams: self.streams, state: "ready")
      switch_video_on
      sealed(create(:stored_file, kind: "video", state:, uploader:, details: { "duration" => 2.0, "streams" => streams }.compact))
    end

    def as_uploaded = I18n.t("stored_files.details.show.picks.as_uploaded")

    def picks_page = Nokogiri::HTML(response.body)

    def field_named(name) = picks_page.at_css("[name='#{name}']")

    it "offers a picker for each kind of track the file has more than one of, labelled from the stored streams alone" do
      video = ready_video
      sign_in(video.uploader)

      get details_path_for(video)

      options = picks_page.css("select[name='audio_track'] option").map { [ it["value"], it.text.squish ] }
      expect(options).to eq([ [ "", as_uploaded ], [ "0", "#{I18n.t('stored_files.details.show.picks.track', count: 1)}, eng, #{I18n.t('stored_files.details.show.picks.stereo')}" ],
                              [ "1", "#{I18n.t('stored_files.details.show.picks.track', count: 2)}, #{I18n.t('stored_files.details.show.picks.mono')}" ] ])
      expect(picks_page.at_css("label[for='#{field_named('audio_track')['id']}']").text.squish).to eq(I18n.t("stored_files.details.show.picks.audio_track.label"))
      expect(field_named("video_track")).to be_nil
    end

    it "offers no track picker for a file whose streams were never stored" do
      video = ready_video(streams: nil)
      sign_in(video.uploader)

      get details_path_for(video)

      expect([ field_named("audio_track"), field_named("video_track") ]).to eq([ nil, nil ])
    end

    it "offers a ready video's other frame and its poster upload, and neither for a recording" do
      video = ready_video
      recording = create(:stored_file, kind: "audio", state: "ready", uploader: video.uploader)
      sign_in(video.uploader)

      get details_path_for(video)
      frame = field_named("poster_at")
      upload = picks_page.at_css("form[action='#{stored_file_poster_path(video.signed_id(purpose: :stored_file))}'] input[type='file'][name='file']")
      get details_path_for(recording)

      expect(frame.attributes.slice("type", "min", "max", "step").transform_values(&:value)).to eq("type" => "number", "min" => "0", "max" => "2", "step" => "1")
      expect(upload).to be_present
      expect([ field_named("poster_at"), picks_page.at_css("input[type='file']") ]).to eq([ nil, nil ])
    end

    it "cleans the file again with the track the owner picks, and goes back to the page" do
      video = ready_video
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "1" }

      expect(response).to redirect_to(details_path_for(video))
      expect(flash[:notice]).to eq(I18n.t("stored_files.details.update.track_picked"))
      expect(video.reload).to have_attributes(state: "processing", edits: { "audio_track" => 1 })
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(video, video.revision)
    end

    it "refuses a track the file does not have, or that is not a whole number, beside the field and in a summary, moving nothing" do
      video = ready_video
      sign_in(video.uploader)

      bodies = [ "5", "1.0", "0x1" ].map do |track|
        patch details_path_for(video), params: { audio_track: track }
        [ response.status, picks_page.at_css("[data-slot='error-summary'] [role='alert']")&.text.to_s, field_named("audio_track")["aria-invalid"],
          picks_page.at_css("##{field_named('audio_track')['aria-describedby'].split.first}")&.text ]
      end

      message = I18n.t("stored_files.details.refused.audio_track")
      expect(bodies).to all(match([ 422, include(message), "true", message ]))
      expect(video.reload).to have_attributes(state: "ready", edits: {})
    end

    it "says a video can't be cleaned again while its owner has the most waiting, beside the field" do
      video = ready_video
      StoredFile::VIDEOS_WAITING_LIMIT.times { create(:stored_file, kind: "video", state: "processing", uploader: video.uploader) }
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "1" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(picks_page.at_css("##{field_named('audio_track')['id']}-error").text).to eq(I18n.t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT))
      expect(video.reload.state).to eq("ready")
    end

    it "sends a pick for a file being prepared back to the page, which says it is being prepared, with no summary" do
      video = ready_video(state: "processing")
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "1" }

      expect(response).to redirect_to(details_path_for(video))
      expect([ response.status, flash[:alert] ]).to eq([ 303, nil ])
      expect(video.reload).to have_attributes(state: "processing", edits: {})
    end

    it "says a file being prepared is, in a status present from the first render that takes focus after a track pick, with no pick forms" do
      video = ready_video(state: "processing")
      sign_in(video.uploader)

      get details_path_for(video)

      status = picks_page.at_css("[role='status'][data-focus-key='pick-track']")
      expect(status.text.squish).to eq(I18n.t("stored_files.details.show.picks.preparing"))
      expect([ field_named("audio_track"), field_named("poster_at"), picks_page.at_css("input[type='file']") ]).to eq([ nil, nil, nil ])
    end

    it "keeps the status region empty and unfocused on a ready file, and keys the track forms to it" do
      video = ready_video
      sign_in(video.uploader)

      get details_path_for(video)

      expect(picks_page.at_css("#picks-status[role='status']").text.squish).to eq("")
      expect(picks_page.at_css("#picks-status")["data-focus-key"]).to be_nil
      expect(field_named("audio_track").ancestors("form").first["data-focus-key"]).to eq("pick-track")
    end

    it "shows a failed file's reason and its track pickers again while it has its original" do
      video = ready_video(state: "failed")
      video.update!(failure: "too_long")
      sign_in(video.uploader)

      get details_path_for(video)

      expect(picks_page.at_css("#picks-failed").text.squish).to include(I18n.t("stored_files.details.show.picks.failed.too_long"))
      expect(field_named("audio_track")).to be_present
    end

    it "shows a failed file's reason, unknown ones in general words, and no pickers once it has no original" do
      video = create(:stored_file, kind: "video", state: "failed", failure: "not_cleaned", uploader: create(:user), details: { "streams" => streams })
      sign_in(video.uploader)

      get details_path_for(video)

      expect(picks_page.at_css("#picks-failed").text.squish).to include(I18n.t("stored_files.details.show.picks.failed.other"))
      expect(field_named("audio_track")).to be_nil
    end

    it "says why a copy failed when the original it came from was removed" do
      copy = create(:stored_file, kind: "video", state: "failed", failure: "original_removed", uploader: create(:user))
      sign_in(copy.uploader)

      get details_path_for(copy)

      expect(picks_page.at_css("#picks-failed").text.squish).to include(I18n.t("stored_files.details.show.picks.failed.original_removed"))
    end

    it "offers no track picker once the original is removed, and says so to a pick from a page loaded before" do
      video = ready_video
      video.remove_original!
      sign_in(video.uploader)

      get details_path_for(video)
      expect(response).to have_http_status(:ok)
      expect(field_named("audio_track")).to be_nil

      patch details_path_for(video), params: { audio_track: "1" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(picks_page.text.squish).to include(I18n.t("stored_files.details.refused.original_removed"))
      expect(video.reload).to have_attributes(state: "ready", edits: {})
    end

    it "selects the track as uploaded while no pick is stored, and the stored pick once one is" do
      video = ready_video
      sign_in(video.uploader)

      get details_path_for(video)
      unpicked = picks_page.at_css("select[name='audio_track'] option[selected]")&.text
      video.update!(edits: { "audio_track" => 1 })
      get details_path_for(video)

      expect(unpicked).to eq(as_uploaded)
      expect(picks_page.at_css("select[name='audio_track'] option[selected]")["value"]).to eq("1")
    end

    it "clears a stored pick when the owner picks the track as uploaded, cleaning the file again" do
      video = ready_video
      video.update!(edits: { "audio_track" => 1 })
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "" }

      expect(flash[:notice]).to eq(I18n.t("stored_files.details.update.track_picked"))
      expect(video.reload).to have_attributes(state: "processing", edits: {})
    end

    it "says nothing changed when the pick is the track already playing, cleaning nothing" do
      video = ready_video
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "" }

      expect(flash[:notice]).to eq(I18n.t("stored_files.details.update.track_unchanged"))
      expect(video.reload.state).to eq("ready")
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
    end

    it "refuses a track pick while the media tools are unavailable, beside the field, leaving the file ready" do
      video = ready_video
      allow(StoredFile::MediaTools).to receive(:available?).and_return(false)
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "1" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(picks_page.at_css("##{field_named('audio_track')['id']}-error").text).to eq(StoredFiles.media_unavailable_sentence(:video))
      expect(video.reload.state).to eq("ready")
    end

    it "refuses a frame pick on a video its workspace turned off since, beside the field, enqueueing nothing" do
      video = ready_video
      video.update!(workspace: create(:workspace, file_limits: { "video" => { "enabled" => false } }))
      sign_in(video.uploader)

      patch details_path_for(video), params: { poster_at: "1" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(picks_page.at_css("##{field_named('poster_at')['id']}-error").text).to eq(StoredFiles.turned_off_sentence(:video))
      expect(StoredFile::PosterJob).not_to have_been_enqueued
    end

    it "refuses a pick past the upload budget with the uploads' sentence, cleaning nothing" do
      video = ready_video
      sign_in(video.uploader)
      allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)

      patch details_path_for(video), params: { audio_track: "1" }

      expect(response).to redirect_to(details_path_for(video))
      expect(flash[:alert]).to eq(I18n.t("direct_uploads.rate_limited"))
      expect(Rails.cache).to have_received(:increment).with(StoredFile::NewFileBudget.key_for(video.uploader), 1, anything)
      expect(video.reload.state).to eq("ready")
    end

    it "spends no upload budget on a description save" do
      video = ready_video
      sign_in(video.uploader)
      allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)

      patch details_path_for(video), params: { stored_file: { description: "A test card" } }

      expect(flash[:notice]).to eq(I18n.t("stored_files.details.update.described"))
    end

    it "keeps a refused second in its field" do
      video = ready_video
      sign_in(video.uploader)

      patch details_path_for(video), params: { poster_at: "1.5" }

      expect(field_named("poster_at")["value"]).to eq("1.5")
    end

    it "keeps a refused track in its picker" do
      video = ready_video
      video.update!(edits: { "audio_track" => 0 })
      sign_in(video.uploader)

      patch details_path_for(video), params: { audio_track: "1.0" }

      expect(picks_page.at_css("select[name='audio_track'] option[selected]")).to be_nil
    end

    it "labels the poster upload with a full phrase" do
      video = ready_video
      sign_in(video.uploader)

      get details_path_for(video)

      expect(picks_page.at_css("label[for='#{picks_page.at_css('input[type=file]')['id']}']").text.squish).to eq(I18n.t("stored_files.details.show.picks.poster_upload"))
      expect(I18n.t("stored_files.details.show.picks.poster_upload")).to match(/\A[[:upper:]]/)
    end

    it "stores another frame, clamped to the video's length, and remakes the poster on the video queue" do
      video = ready_video
      sign_in(video.uploader)

      patch details_path_for(video), params: { poster_at: "99" }

      expect(response).to redirect_to(details_path_for(video))
      expect(flash[:notice]).to eq(I18n.t("stored_files.details.update.frame_picked"))
      expect(video.reload.edits).to include("poster_at" => 2)
      expect(StoredFile::PosterJob).to have_been_enqueued.with(video)
    end

    it "refuses a frame that is not a whole number of seconds beside the field" do
      video = ready_video
      sign_in(video.uploader)

      patch details_path_for(video), params: { poster_at: "soon" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(field_named("poster_at")["aria-invalid"]).to eq("true")
      expect(picks_page.at_css("##{field_named('poster_at')['id']}-error").text).to eq(I18n.t("stored_files.details.refused.poster_at", max: 2))
      expect(video.reload.edits).to eq({})
    end

    def recording_with_cover(shown:)
      recording = create(:stored_file, kind: "audio", state: "ready", uploader: create(:user))
      [ recording, recording.children.create!(kind: "image", slot: "cover", state: "ready", uploader: recording.uploader, edits: { "shown" => shown }, width: 64, height: 64) ]
    end

    it "shows a recording's cover art to its owner, hidden, with a button that shows it" do
      recording, cover = recording_with_cover(shown: false)
      sign_in(recording.uploader)

      get details_path_for(recording)

      expect(picks_page.at_css("img[src='#{stored_file_path(cover.signed_id(purpose: :stored_file), size: StoredFile::SIZES.first)}']")["alt"]).to eq(I18n.t("stored_files.details.show.picks.cover.preview"))
      expect(picks_page.at_css("form input[name='cover_shown']")["value"]).to eq("true")
      expect(picks_page.css("button").map { it.text.squish }).to include(I18n.t("stored_files.details.show.picks.cover.show"))
    end

    it "shows and hides the cover art, and goes back to the page" do
      recording, cover = recording_with_cover(shown: false)
      sign_in(recording.uploader)

      patch details_path_for(recording), params: { cover_shown: "true" }
      shown = [ flash[:notice], cover.reload.edits ]
      patch details_path_for(recording), params: { cover_shown: "false" }

      expect(shown).to eq([ I18n.t("stored_files.details.update.cover_shown"), { "shown" => true } ])
      expect([ flash[:notice], cover.reload.edits ]).to eq([ I18n.t("stored_files.details.update.cover_hidden"), { "shown" => false } ])
    end

    it "is not found for a reader who may see the file, whatever the pick, and changes nothing" do
      workspace = create(:workspace)
      video = sealed(create(:stored_file, kind: "video", state: "ready", holder: workspace, workspace:, uploader: create(:user), details: { "duration" => 2.0, "streams" => streams }))
      video.children.create!(kind: "image", slot: "cover", state: "ready", uploader: video.uploader, edits: { "shown" => false })
      sign_in(reader_of(video))

      statuses = [ { audio_track: "1" }, { poster_at: "1" }, { cover_shown: "true" } ].map do |params|
        patch details_path_for(video), params: params
        response.status
      end

      expect(statuses).to eq([ 404, 404, 404 ])
      expect(video.reload).to have_attributes(state: "ready", edits: {})
      expect(video.children.sole.edits).to eq("shown" => false)
    end
  end
end
