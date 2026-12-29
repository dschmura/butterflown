# frozen_string_literal: true

require "rails_helper"

# What a reader's page keeps of a video; see /docs/developer/stored-files.
RSpec.describe "A video in a document", type: :request do
  include StoredFileFixtures

  def video_in_a_document(state: "ready", caption: nil, details: { "duration" => 2.4 })
    project = create(:project)
    sign_in(project.created_by)
    video = create(:stored_file, kind: "video", uploader: project.created_by, workspace: project.workspace)
    resource = create(:resource, project:, resourceable: create(:document))
    resource.resourceable.write(%(<action-text-attachment sgid="#{video.attachable_sgid}"#{%( caption="#{caption}") if caption}></action-text-attachment>),
                                by: project.created_by, workspace: project.workspace)
    video.reload.update!(state:, details:, width: 64, height: 36)
    [ video, resource ]
  end

  it "is a card: the player, its caption, then a line with what it is and its details" do
    _, resource = video_in_a_document(caption: "The spring concert")

    get workspace_project_resource_path(resource.project.workspace, resource.project, resource)

    card = Nokogiri::HTML(response.body).at_css("figure.attachment--card")
    expect(card.element_children.map { |part| part["class"].to_s[/attachment__\w+/] || part.name }).to eq(%w[video attachment__caption attachment__facts])
    expect(card.at_css("figcaption").text).to eq("The spring concert")
    expect(card.at_css(".attachment__facts").text.squish).to start_with("Video, 0:02").and include(I18n.t("stored_files.stored_file.details_link"))
  end

  it "is no card while it is being prepared" do
    _, resource = video_in_a_document(state: "processing")

    get workspace_project_resource_path(resource.project.workspace, resource.project, resource)

    figure = Nokogiri::HTML(response.body).at_css("figure.attachment--file")
    expect(figure["class"]).not_to include("attachment--card")
    expect(figure.text).to include(I18n.t("stored_files.stored_file.preparing_video"))
  end

  def sanitized(html) = Nokogiri::HTML5.fragment(ApplicationController.helpers.sanitize_action_text_content(ActionText::Content.new(html)))

  it "keeps a player's poster, playsinline and preload none through the readers' sanitizer" do
    html = %(<video controls preload="auto" poster="/files/p" playsinline src="/files/v" title="Video, 0:02"></video>)

    player = sanitized(html).at_css("video")

    expect(player.attributes.transform_values(&:value)).to eq("controls" => "", "preload" => "none", "poster" => "/files/p", "playsinline" => "",
                                                              "src" => "/files/v", "title" => "Video, 0:02")
  end

  it "keeps a caption track inside a player, with its kind, language and label" do
    html = %(<video controls preload="none"><track kind="captions" src="/files/c" srclang="en" label="English"></video>)

    track = sanitized(html).at_css("video > track")

    expect(track&.attributes&.transform_values(&:value)).to eq("kind" => "captions", "src" => "/files/c", "srclang" => "en", "label" => "English")
  end

  it "keeps a poster and a track's src only when each names a stored file's served path" do
    html = %(<video poster="/files/abc?size=1280"><track kind="captions" src="/files/def"></video>) +
           %(<video poster="https://www.gravatar.com/avatar/x"><track kind="captions" src="https://elsewhere.test/c.vtt"></video>) +
           %(<video poster="//files/abc"><track src="/files/def/original"></video>) +
           %(<video poster="/files/abc?size=1280&amp;next=x"><track src="/\\elsewhere.test/c.vtt"></video>) +
           %(<video poster=""><track src=""></video>) +
           %(<video poster="/files/%2E%2E"><track src="/files/%2e%2e/def"></video>)

    kept = sanitized(html).css("video")

    expect(kept.map { [ it["poster"], it.at_css("track")["src"] ] }).to eq([ [ "/files/abc?size=1280", "/files/def" ], [ nil, nil ], [ nil, nil ], [ nil, nil ], [ nil, nil ], [ nil, nil ] ])
  end

  it "drops a track's javascript: or data: src" do
    html = %(<video><track src="javascript:steal()"><track src="data:text/vtt,WEBVTT"></video>)

    tracks = sanitized(html).css("track")

    expect(tracks.map { it["src"] }).to eq([ nil, nil ])
  end

  it "drops what an in-document seek link would need: data attributes, ids and the controller hooks" do
    html = %(<a href="#t=12" id="chapter-1" data-controller="seek" data-action="click->seek#go" data-seek-at-value="12">0:12</a>)

    link = sanitized(html).at_css("a")

    expect(link.attributes.keys).to eq(%w[href])
  end

  it "still strips a script, an event handler and an autoplay from a player and its track" do
    html = %(<video controls autoplay loop onplay="steal()" preload="auto"><track src="/c" onload="steal()"></video><script>steal()</script>)

    kept = sanitized(html).to_html

    expect(kept).not_to match(/script|onplay|onload|autoplay|loop/)
    expect(kept).to include('preload="none"')
  end

  it "draws one player the reader starts: controls, inline, nothing loaded, nothing autoplayed or looped, sized to the video" do
    video, resource = video_in_a_document

    player = page_of(resource).at_css("figure.attachment video")

    expect(player.attributes.keys).to include("controls", "playsinline", "preload", "src")
    expect(player.attributes.keys).not_to include("autoplay", "loop", "muted")
    expect(player["preload"]).to eq("none")
    expect(player["src"]).to eq(served_path(video))
    expect([ player["width"], player["height"] ]).to eq(%w[64 36])
  end

  it "draws the poster child's document-sized copy as the player's poster" do
    video, resource = video_in_a_document
    poster = ready_stored_file(parent: video, workspace: video.workspace, uploader: video.uploader, slot: "poster")

    player = page_of(resource).at_css("figure.attachment video")

    expect(player["poster"]).to eq(served_path(poster, size: StoredFile::DOCUMENT_SIZE))
  end

  it "draws no poster while the poster child is still being prepared" do
    video, resource = video_in_a_document
    create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, slot: "poster", state: "processing")

    player = page_of(resource).at_css("figure.attachment video")

    expect(player.attributes.keys).not_to include("poster")
  end

  it "labels the player with visible text, the same as its title" do
    _, resource = video_in_a_document

    figure = page_of(resource).at_css("figure.attachment")

    expect(figure.at_css("p.attachment__label").text).to eq(I18n.t("stored_files.stored_file.video", duration: "0:02"))
    expect(figure.at_css("video")["title"]).to eq(figure.at_css("p.attachment__label").text)
  end

  it "names the player with the writer's caption, and leaves the label under the caption without it" do
    _, resource = video_in_a_document(caption: "Site visit")

    figure = page_of(resource).at_css("figure.attachment")

    announced = "#{I18n.t('stored_files.stored_file.video', duration: '0:02')}#{I18n.t('stored_files.stored_file.video_caption', caption: 'Site visit')}"
    expect(figure.at_css("video")["title"]).to eq(announced)
    expect(figure.at_css("figcaption").text).to eq("Site visit")
    expect(figure.at_css("p.attachment__label").text).to eq(I18n.t("stored_files.stored_file.video", duration: "0:02"))
  end

  it "leaves the length out of the label and title when none was read" do
    _, resource = video_in_a_document(details: {})

    figure = page_of(resource).at_css("figure.attachment")

    expect(figure.at_css("video")["title"]).to eq(I18n.t("stored_files.stored_file.video_unlengthed"))
  end

  it "draws a caption track for each shown caption child, and none for a hidden one" do
    video, resource = video_in_a_document
    shown = create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, kind: "caption", state: "ready",
                                 label: "English", edits: { "language" => "en", "shown" => true })
    create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, kind: "caption", state: "ready", label: "Hidden")

    tracks = page_of(resource).css("figure.attachment video > track")

    expect(tracks.map { it.attributes.transform_values(&:value) }).to eq([ { "kind" => "captions", "src" => served_path(shown), "srclang" => "en", "label" => "English" } ])
  end

  it "says a video still being cleaned is being prepared, with no player" do
    _, resource = video_in_a_document(state: "processing")

    page = page_of(resource)

    expect(page.at_css("figure.attachment video")).to be_nil
    expect(page.at_css("figure.attachment .attachment__label").text).to eq(I18n.t("stored_files.stored_file.preparing_video"))
  end

  it "says a video that could not be kept could not be, with no player" do
    _, resource = video_in_a_document(state: "failed")

    page = page_of(resource)

    expect(page.at_css("figure.attachment video")).to be_nil
    expect(page.at_css("figure.attachment .attachment__label").text).to eq(I18n.t("stored_files.stored_file.failed_video"))
  end

  it "takes a video with no sound track to ready, and draws it with its length" do
    require_media_tools("ffmpeg", "ffprobe", "exiftool", "perl")
    video, resource = video_in_a_document(state: "processing", details: {})
    Dir.mktmpdir("videos") do |made|
      system("sh", Rails.root.join("spec/fixtures/files/stored_files/video/make.sh").to_s, made, out: File::NULL, exception: true)
      File.open(File.join(made, "tracks.mov"), "rb") { video.seal_upload!(it) }
    end
    switch_video_on
    video.process(video.revision)

    figure = page_of(resource).at_css("figure.attachment")

    expect(video.reload.state).to eq("ready")
    expect(figure.at_css("video")["title"]).to eq(I18n.t("stored_files.stored_file.video", duration: "0:01"))
  end
end
