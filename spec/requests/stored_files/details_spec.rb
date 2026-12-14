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
end
