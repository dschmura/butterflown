require "rails_helper"

# A stored file in a document's body, drawn for a reader in whatever state it is in when the page renders.
RSpec.describe "A document's stored files", type: :request do
  include StoredFileFixtures

  def reader_page_with(state: "ready", alt: "A bar chart", caption: "Sales by quarter")
    user = create(:user)
    workspace = create(:workspace)
    create(:membership, :owner, user: user, workspace: workspace)
    project = create(:project, workspace: workspace, created_by: user)
    resource = create(:resource, project: project, created_by: user, resourceable: create(:document))
    stored_file = stored_file_in(resource.resourceable, workspace, user, state)
    resource.resourceable.update!(body: ActionText::Content.new(ActionController::Base.helpers.content_tag("action-text-attachment", "", saved_node(stored_file, alt:, caption:))))
    sign_in(user)
    [ workspace_project_resource_path(workspace, project, resource), stored_file ]
  end

  # The node as Lexxy saves it once the editor has the file's url, with the filename and size it also sends.
  def saved_node(stored_file, alt:, caption:)
    { sgid: stored_file.attachable_sgid, "content-type": "image/jpeg", url: "#{served_path(stored_file, size: StoredFile::DOCUMENT_SIZE)}", filename: "chart-from-the-field.jpg", filesize: 2048,
      alt:, caption:, width: 800, height: 600 }.compact
  end

  def page = Nokogiri::HTML(response.body)

  def stored_file_in(document, workspace, user, state)
    return ready_stored_file(uploader: user, workspace:, holder: document) if state == "ready"

    create(:stored_file, uploader: user, workspace:, holder: document, state:, failure: ("not_allowed" if state == "failed"))
  end

  def figure = page.at_css("figure.attachment")

  describe "a ready one" do
    it "draws the image from the serving route at the largest sized copy" do
      path, stored_file = reader_page_with

      get path

      expect(figure.at_css("img")["src"]).to eq(served_path(stored_file, size: StoredFile::DOCUMENT_SIZE))
    end

    it "offers the four sized copies, each with its width" do
      path, stored_file = reader_page_with

      get path

      candidates = figure.at_css("img")["srcset"].split(",").map(&:strip)
      expect(candidates).to eq(StoredFile::SIZES.map { |width| "#{served_path(stored_file, size: width)} #{width}w" })
    end

    it "gives the image the size it is drawn at, lazy loading and the writer's alt text" do
      path, _stored_file = reader_page_with

      get path

      expect(figure.at_css("img").attributes.transform_values(&:value)).to include(
        "width" => "384", "height" => "512", "loading" => "lazy", "alt" => "A bar chart", "sizes" => "(min-width: 43rem) 40rem, calc(100vw - 3rem)"
      )
    end

    it "shows the writer's caption under the image" do
      path, = reader_page_with

      get path

      expect(figure.at_css("figcaption").text).to eq("Sales by quarter")
    end

    it "leaves the alt text empty when the writer gave none, never the file name" do
      path, = reader_page_with(alt: nil)

      get path

      expect(figure.at_css("img")["alt"]).to eq("")
    end

    it "carries no url, file name or file size anywhere on the reader's page" do
      path, = reader_page_with

      get path

      expect(page.css("[url], [filename], [filesize]")).to be_empty
      expect(page.text).not_to include("chart-from-the-field")
    end

    it "shows a reader the date taken under the image once its owner shows it" do
      path, stored_file = reader_page_with
      stored_file.update!(details: { "taken_at" => "2026-05-04T10:20:30+02:00", "gps_latitude" => 51.5 })
      stored_file.show_detail!("taken_at", by: stored_file.uploader)
      sign_in(create(:project_membership, :viewer, project: stored_file.holder.resource.project).user)

      get path

      date = I18n.l(Date.new(2026, 5, 4), format: :long)
      expect(figure.at_css("time").attributes.transform_values(&:value)).to include("datetime" => "2026-05-04")
      expect(figure.text.squish).to include(I18n.t("stored_files.stored_file.taken_on_html", date:))
      expect(figure.text).not_to include("51.5")
    end

    it "gives the file's owner a link to its details page, named with the caption" do
      path, stored_file = reader_page_with

      get path

      link = figure.at_css("a[href='#{stored_file_details_path(stored_file.signed_id(purpose: :stored_file))}']")
      expect(link.text.squish).to eq("#{I18n.t("stored_files.stored_file.details_link")}#{I18n.t("stored_files.stored_file.details_link_name", name: "Sales by quarter")}")
    end

    it "never shows a reader who is not the owner the link to the details page" do
      path, stored_file = reader_page_with
      sign_in(create(:project_membership, :viewer, project: stored_file.holder.resource.project).user)

      get path

      expect(figure.at_css("img")).to be_present
      expect(figure.css("a").map { |link| link["href"] }).not_to include(a_string_ending_with("/details"))
    end

    it "draws a shown date taken no calendar holds as no date, rather than failing the reader's page" do
      path, stored_file = reader_page_with
      stored_file.update!(details: { "taken_at" => "2026-02-30T10:00:00" })
      stored_file.update!(shown_details: [ "taken_at" ])

      get path

      expect(response).to have_http_status(:ok)
      expect(figure.at_css("time")).to be_nil
    end

    it "keeps the caption the figure's last child, after the date and the owner's link" do
      path, stored_file = reader_page_with
      stored_file.update!(details: { "taken_at" => "2026-05-04T10:20:30+02:00" })
      stored_file.show_detail!("taken_at", by: stored_file.uploader)

      get path

      expect(figure.element_children.map(&:name).last(3)).to eq(%w[p a figcaption])
    end

    it "keeps the date taken off the page while it is hidden" do
      path, stored_file = reader_page_with
      stored_file.update!(details: { "taken_at" => "2026-05-04T10:20:30+02:00" })

      get path

      expect(figure.at_css("time")).to be_nil
      expect(figure.text).not_to include(I18n.l(Date.new(2026, 5, 4), format: :long))
    end

    it "uses the file's description as the alt text when the writer gave none" do
      path, stored_file = reader_page_with(alt: nil)
      stored_file.update!(description: "A red lighthouse on a grey shore")

      get path

      expect(figure.at_css("img")["alt"]).to eq("A red lighthouse on a grey shore")
    end

    it "keeps the writer's alt text over the file's description" do
      path, stored_file = reader_page_with
      stored_file.update!(description: "A red lighthouse on a grey shore")

      get path

      expect(figure.at_css("img")["alt"]).to eq("A bar chart")
    end
  end

  describe "several, on one reader's page" do
    def document_with_files_by(project, uploaders)
      resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
      stored_files = uploaders.map { |uploader| ready_stored_file(uploader:, workspace: project.workspace, holder: resource.resourceable) }
      nodes = stored_files.map { |stored_file| ActionController::Base.helpers.content_tag("action-text-attachment", "", saved_node(stored_file, alt: "A chart", caption: "Chart #{stored_file.id}")) }
      resource.resourceable.update!(body: ActionText::Content.new(nodes.join))
      [ workspace_project_resource_path(project.workspace, project, resource), stored_files ]
    end

    def make_recordings(stored_files)
      stored_files.each { |stored_file| stored_file.update!(kind: "audio", transcript: "<p>Words #{stored_file.id}</p>") }
    end

    def other_uploaders(count) = Array.new(count) { create(:user) }

    def details_hrefs = page.css("a").map { |link| link["href"] }.select { |href| href.end_with?("/details") }

    it "reads no more users for three files than for one when the reader uploaded none of them" do
      project = create(:project)
      reader = create(:project_membership, :viewer, project:).user
      one_file, = document_with_files_by(project, other_uploaders(1))
      three_files, = document_with_files_by(project, other_uploaders(3))
      sign_in(reader)
      get one_file

      reads_for_one = count_selects_touching('"users"') { get one_file }
      reads_for_three = count_selects_touching('"users"') { get three_files }

      expect(reads_for_three).to eq(reads_for_one)
      expect(details_hrefs).to be_empty
    end

    it "reads no more attachments for three files than for one" do
      project = create(:project)
      reader = create(:project_membership, :viewer, project:).user
      one_file, = document_with_files_by(project, other_uploaders(1))
      three_files, = document_with_files_by(project, other_uploaders(3))
      sign_in(reader)
      get one_file

      reads_for_one = count_selects_touching('"active_storage_attachments"') { get one_file }
      reads_for_three = count_selects_touching('"active_storage_attachments"') { get three_files }

      expect(reads_for_one).to be_positive
      expect(reads_for_three).to eq(reads_for_one)
    end

    it "reads no more transcripts for three recordings than for one, and draws each its own" do
      project = create(:project)
      reader = create(:project_membership, :viewer, project:).user
      one_file, recordings = document_with_files_by(project, other_uploaders(1))
      three_files, more_recordings = document_with_files_by(project, other_uploaders(3))
      make_recordings(recordings + more_recordings)
      sign_in(reader)
      get one_file

      reads_for_one = count_selects_touching('"action_text_rich_texts"') { get one_file }
      reads_for_three = count_selects_touching('"action_text_rich_texts"') { get three_files }

      expect(reads_for_three).to eq(reads_for_one)
      expect(page.css(".attachment__transcript").map { |transcript| transcript.text[/Words \d+/] }).to eq(more_recordings.map { |recording| "Words #{recording.id}" })
    end

    it "gives someone the details link of each of the files they uploaded" do
      project = create(:project)
      path, stored_files = document_with_files_by(project, [ project.created_by ] * 3)
      sign_in(project.created_by)

      get path

      expect(details_hrefs).to match_array(stored_files.map { |stored_file| stored_file_details_path(stored_file.signed_id(purpose: :stored_file)) })
    end

    it "gives a reader the details link of the one file they uploaded among others' files, and no other" do
      project = create(:project)
      reader = create(:project_membership, :viewer, project:).user
      path, stored_files = document_with_files_by(project, [ other_uploaders(1).sole, reader, other_uploaders(1).sole ])
      sign_in(reader)

      get path

      expect(details_hrefs).to eq([ stored_file_details_path(stored_files.second.signed_id(purpose: :stored_file)) ])
    end
  end

  %w[waiting processing].each do |state|
    describe "one that is #{state}" do
      it "says the image is being prepared and requests no image" do
        path, = reader_page_with(state:)

      get path

        expect(figure.text).to include(I18n.t("stored_files.stored_file.preparing"))
        expect(figure.at_css("img")).to be_nil
      end

      it "still shows the caption" do
        path, = reader_page_with(state:)

      get path

        expect(figure.at_css("figcaption").text).to eq("Sales by quarter")
      end
    end
  end

  describe "one that failed" do
    it "says the file could not be kept in words for a reader, requests no image and shows no failure code" do
      path, = reader_page_with(state: "failed")

      get path

      expect(figure.text).to include(I18n.t("stored_files.stored_file.failed"))
      expect(figure.at_css("img")).to be_nil
      expect(figure.text).not_to include("not_allowed")
    end
  end
end

RSpec.describe "A document's stored PDFs", type: :request do
  include StoredFileFixtures
  include QpdfHelpers

  def reader_page_with_pdf(state: "ready", caption: "Minutes of the meeting")
    user = create(:user)
    project = create(:project, workspace: user.workspaces.sole, created_by: user)
    resource = create(:resource, project:, created_by: user, resourceable: create(:document))
    stored_file = create(:stored_file, kind: "pdf", uploader: user, workspace: project.workspace, holder: resource.resourceable, state: state == "ready" ? "waiting" : state)
    if state == "ready"
      stored_file.seal_upload!(StringIO.new(sample_pdf))
      stored_file.process(stored_file.begin_processing!)
    end
    node = { sgid: stored_file.attachable_sgid, "content-type": "application/pdf", filename: "board-minutes.pdf", filesize: 2048, caption: }.compact
    resource.resourceable.update!(body: ActionText::Content.new(ActionController::Base.helpers.content_tag("action-text-attachment", "", node)))
    sign_in(user)
    [ workspace_project_resource_path(project.workspace, project, resource), stored_file ]
  end

  def figure = Nokogiri::HTML(response.body).at_css("figure.attachment")

  it "draws a ready PDF as a card linking to the served file, named for what it is, never for its file name" do
    path, stored_file = reader_page_with_pdf

    get path

    link = figure.at_css("a")
    expect(link["href"]).to eq(served_path(stored_file))
    expect(link.text.squish).to start_with(I18n.t("stored_files.stored_file.download_pdf"))
    expect(figure.at_css("img")).to be_nil
    expect(response.body).not_to include("board-minutes")
  end

  it "names a captioned PDF's link with its caption, so the link says which PDF it downloads" do
    path, = reader_page_with_pdf

    get path

    expect(figure.at_css("a").text.squish).to eq("#{I18n.t("stored_files.stored_file.download_pdf")}#{I18n.t("stored_files.stored_file.download_pdf_caption", caption: "Minutes of the meeting")}")
  end

  it "gives a PDF's owner a link to its details page, beside the download link" do
    path, stored_file = reader_page_with_pdf

    get path

    expect(figure.css("a").map { |link| link["href"] }).to eq([ served_path(stored_file), stored_file_details_path(stored_file.signed_id(purpose: :stored_file)) ])
  end

  it "shows a PDF's date taken under its card once its owner shows it" do
    path, stored_file = reader_page_with_pdf
    stored_file.update!(details: { "taken_at" => "2026-05-04T10:20:30+02:00" })
    stored_file.show_detail!("taken_at", by: stored_file.uploader)

    get path

    expect(figure.at_css("time")["datetime"]).to eq("2026-05-04")
  end

  it "names a described PDF's link by its description, keeping the caption after it" do
    path, stored_file = reader_page_with_pdf
    stored_file.update!(description: "The spring minutes")

    get path

    caption = I18n.t("stored_files.stored_file.download_pdf_caption", caption: "Minutes of the meeting")
    expect(figure.at_css("a").text.squish).to eq("#{I18n.t("stored_files.stored_file.download_named", name: "The spring minutes")}#{caption}")
  end

  it "names an uncaptioned PDF's link by its text alone" do
    path, = reader_page_with_pdf(caption: nil)

    get path

    expect(figure.at_css("a").text.squish).to eq(I18n.t("stored_files.stored_file.download_pdf"))
  end

  it "shows the writer's caption under a ready PDF's card" do
    path, = reader_page_with_pdf

    get path

    expect(figure.at_css("figcaption").text).to eq("Minutes of the meeting")
  end

  %w[waiting processing].each do |state|
    it "says a #{state} PDF is being prepared, with no link" do
      path, = reader_page_with_pdf(state:)

      get path

      expect(figure.text).to include(I18n.t("stored_files.stored_file.preparing_pdf"))
      expect(figure.at_css("a, img")).to be_nil
    end
  end

  it "says a failed PDF could not be kept, with no link" do
    path, = reader_page_with_pdf(state: "failed")

    get path

    expect(figure.text).to include(I18n.t("stored_files.stored_file.failed"))
    expect(figure.at_css("a, img")).to be_nil
  end
end

RSpec.describe StoredFile, "as a document's attachable", type: :model do
  include StoredFileFixtures

  it "draws nothing of its own in the editor, so Lexxy keeps its image node" do
    expect(create(:stored_file).to_editor_content_attachment_partial_path).to be_nil
  end

  it "hands the editor the ready file's document-sized copy, without its file name or size" do
    stored_file = ready_stored_file(uploader: create(:user))

    attributes = stored_file.to_rich_text_attributes

    expect(attributes[:url]).to eq(Rails.application.routes.url_helpers.stored_file_path(stored_file.signed_id(purpose: :stored_file), size: StoredFile::DOCUMENT_SIZE))
    expect(attributes.keys).not_to include(:filename, :filesize)
  end

  it "hands the editor a ready PDF's served file, which has no sized copy" do
    stored_file = create(:stored_file, kind: "pdf", state: "ready")

    attributes = stored_file.to_rich_text_attributes

    expect(attributes[:url]).to eq(Rails.application.routes.url_helpers.stored_file_path(stored_file.signed_id(purpose: :stored_file)))
  end

  it "names a PDF when nothing is attached" do
    expect(create(:stored_file, kind: "pdf").attachable_content_type).to eq("application/pdf")
  end

  it "hands the editor the uploader's preview while the file is waiting" do
    stored_file = create(:stored_file)

    attributes = stored_file.to_rich_text_attributes

    expect(attributes[:url]).to eq(Rails.application.routes.url_helpers.stored_file_preview_path(stored_file.signed_id(purpose: :stored_file)))
    expect(attributes.keys).not_to include(:filename, :filesize)
  end

  it "names the cleaned file's type when it is known" do
    stored_file = ready_stored_file(uploader: create(:user))

    expect(stored_file.attachable_content_type).to eq("image/jpeg")
  end

  it "names the type of a raw upload from before while there is no cleaned file" do
    stored_file = hold_raw_upload_from_before(create(:stored_file), fixture_bytes("alpha.png"), declared: "image/png")

    expect(stored_file.attachable_content_type).to eq("image/png")
  end

  it "names any image when nothing is attached" do
    expect(create(:stored_file).attachable_content_type).to eq("image/*")
  end
end
