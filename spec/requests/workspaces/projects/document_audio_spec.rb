# frozen_string_literal: true

require "rails_helper"

# What a reader's page keeps of a recording, through the real ffmpeg the audio fixtures are made with.
RSpec.describe "A recording in a document", type: :request, skip: (%w[ffmpeg ffprobe exiftool].all? { |tool| ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } } ? false : "ffmpeg, ffprobe and exiftool must be on the PATH") do
  include StoredFileFixtures

  before(:context) do
    @made_recordings = Dir.mktmpdir("recordings")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/audio/make.sh").to_s, @made_recordings, out: File::NULL, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@made_recordings) }

  def recording_in_a_document(state: "ready", caption: nil)
    project = create(:project)
    sign_in(project.created_by)
    stored_file = create(:stored_file, kind: "audio", uploader: project.created_by, workspace: project.workspace)
    stored_file.upload.attach(io: StringIO.new(File.binread(File.join(@made_recordings, "tagged.m4a"))), filename: "upload",
                              content_type: "audio/mp4", identify: false)
    resource = create(:resource, project:, resourceable: create(:document))
    resource.resourceable.write(%(<action-text-attachment sgid="#{stored_file.attachable_sgid}"#{%( caption="#{caption}") if caption}></action-text-attachment>),
                                by: project.created_by, workspace: project.workspace)
    stored_file.reload.process(stored_file.revision) if state == "ready"
    [ stored_file.reload, resource ]
  end

  it "draws one audio player the reader controls: controls, nothing loaded, nothing autoplayed, nothing looped" do
    stored_file, resource = recording_in_a_document

    player = page_of(resource).at_css("figure.attachment audio")

    expect(player.attributes.keys).to include("controls", "preload", "src")
    expect(player["preload"]).to eq("none")
    expect(player.attributes.keys).not_to include("autoplay", "loop")
    expect(player["src"]).to eq(stored_file_path(stored_file.signed_id(purpose: :stored_file)))
  end

  def cover_for(stored_file, shown:)
    stored_file.children.create!(kind: "image", slot: "cover", state: "ready", uploader: stored_file.uploader, workspace: stored_file.workspace,
                                 edits: { "shown" => shown }, width: 64, height: 64)
  end

  it "draws a shown cover beside the player as a decorative picture, its smallest sized copy, through the readers' sanitizer" do
    stored_file, resource = recording_in_a_document
    cover = cover_for(stored_file, shown: true)

    figure = page_of(resource).at_css("figure.attachment")

    picture = figure.at_css("img")
    expect(picture["src"]).to eq(stored_file_path(cover.signed_id(purpose: :stored_file), size: StoredFile::SIZES.first))
    expect(picture.attributes).to include("alt")
    expect(picture["alt"]).to eq("")
    expect([ picture["width"], picture["height"] ]).to eq(%w[64 64])
    expect(figure.at_css("audio")).to be_present
  end

  it "draws no cover its owner has not shown" do
    stored_file, resource = recording_in_a_document
    cover_for(stored_file, shown: false)

    figure = page_of(resource).at_css("figure.attachment")

    expect(figure.at_css("img")).to be_nil
    expect(figure.at_css("audio")).to be_present
  end

  it "labels the player with visible text, the same as its title, that the readers' sanitizer keeps" do
    _, resource = recording_in_a_document

    figure = page_of(resource).at_css("figure.attachment")

    expect(figure.at_css("p.attachment__label").text).to eq(I18n.t("stored_files.stored_file.audio", duration: "0:03"))
    expect(figure.at_css("audio")["title"]).to eq(figure.at_css("p.attachment__label").text)
    expect(figure.at_css("audio").attributes.keys).not_to include("aria-label", "aria-labelledby")
    expect(figure.at_css("p.attachment__label")["class"]).to include("text-text-body")
    expect(figure.at_css("p.attachment__label")["class"]).not_to include("text-text-muted")
  end

  it "adds the writer's caption to both the label's announced text and the title" do
    _, resource = recording_in_a_document(caption: "Standup")

    figure = page_of(resource).at_css("figure.attachment")

    announced = "#{I18n.t('stored_files.stored_file.audio', duration: '0:03')}#{I18n.t('stored_files.stored_file.audio_caption', caption: 'Standup')}"
    expect(figure.at_css("p.attachment__label").text).to eq(announced)
    expect(figure.at_css("audio")["title"]).to eq(announced)
    expect(figure.at_css("p.attachment__label .sr-only").text).to eq(I18n.t("stored_files.stored_file.audio_caption", caption: "Standup"))
  end

  it "leaves the length out of the label and title when none was read" do
    stored_file, resource = recording_in_a_document
    stored_file.update!(details: stored_file.details.except("duration"))

    figure = page_of(resource).at_css("figure.attachment")

    expect(figure.at_css("audio")["title"]).to eq(I18n.t("stored_files.stored_file.audio_unlengthed"))
    expect(figure.at_css("p.attachment__label").text).to eq(I18n.t("stored_files.stored_file.audio_unlengthed"))
  end

  it "keeps preload only as none, whatever a body or a template says" do
    html = %(<audio controls preload="auto" src="/x"></audio><video preload="metadata"></video><audio preload="none"></audio>)

    kept = Nokogiri::HTML5.fragment(ApplicationController.helpers.sanitize_action_text_content(ActionText::Content.new(html)))

    expect(kept.css("[preload]").map { it["preload"] }).to eq(%w[none none none])
  end

  it "still strips a script, an event handler and a javascript: link, the scrubber that keeps preload being the app's whole sanitizer" do
    html = %(<p onclick="steal()">Hi <a href="javascript:steal()">link</a></p><img src="/x" onerror="steal()"><script>steal()</script><audio controls preload="auto" onplay="steal()"></audio>)

    kept = ApplicationController.helpers.sanitize_action_text_content(ActionText::Content.new(html))

    expect(kept).not_to match(/<script|onclick|onerror|onplay|javascript:/)
    expect(kept).to include("Hi", "link", 'preload="none"')
  end

  it "never shows the file name, the sealed name or the blob's signed id" do
    stored_file, resource = recording_in_a_document

    page_of(resource)

    expect(response.body).not_to include("tagged", "file.m4a", stored_file.file.blob.signed_id)
  end

  it "says a recording still being cleaned is being prepared, with no player" do
    _, resource = recording_in_a_document(state: "processing")

    page = page_of(resource)

    expect(page.at_css("figure.attachment audio")).to be_nil
    expect(page.at_css("figure.attachment").text).to include(I18n.t("stored_files.stored_file.preparing_audio"))
  end

  it "tells the editor a cleaned recording is an audio/mp4 file" do
    stored_file, = recording_in_a_document

    expect(stored_file.attachable_content_type).to eq("audio/mp4")
  end
end
