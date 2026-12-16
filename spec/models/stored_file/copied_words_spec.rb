require "rails_helper"

# A recording copied into other writing keeps the words its readers rely on: its captions and its transcript.
RSpec.describe StoredFile, "the words a copied recording keeps", type: :model do
  include ActiveJob::TestHelper

  def original_of(recording, bytes = "sealed") = recording.original.attach(io: StringIO.new(bytes), filename: "original", content_type: "application/octet-stream")

  def recording(kind: "video") = create(:stored_file, kind:, state: "ready", workspace: create(:workspace)).tap { original_of(it) }

  def caption_on(video, said:, language: "en", **edits)
    caption = StoredFile.create_sealed!(StringIO.new("1\n00:00:01,000 --> 00:00:02,000\n#{said}\n"), parent: video, kind: "caption", state: "processing",
      workspace: video.workspace, uploader: video.uploader, label: "English", edits: { "language" => language, "shown" => true }.merge(edits.stringify_keys))
    caption.tap { it.process(it.revision) }.reload
  end

  # The recording's own job needs real sound or pictures, so only its captions' are run.
  def copy_of(source)
    copy = source.copy_for(holder: create(:document), workspace: source.workspace, by: create(:user))
    copy.captions.each do |caption|
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(caption, caption.revision)
      caption.process(caption.revision)
    end
    copy.reload
  end

  it "copies each ready caption as the copy's own, sealed again, shown or hidden as it was" do
    video = recording
    shown = caption_on(video, said: "Hello")
    hidden = caption_on(video, said: "Planted", track: 0, shown: false)

    copy = copy_of(video)

    expect(copy.captions.map { [ it.state, it.language, it.label, it.edits["shown"], it.copied_from ] }).to eq([ [ "ready", "en", "English", true, shown ], [ "ready", "en", "English", false, hidden ] ])
    expect(copy.captions.map { it.file.download[/Hello|Planted/] }).to eq(%w[Hello Planted])
    expect(copy.captions.first.opened_original.read).to include("Hello")
    expect(copy.captions.map(&:holder).uniq).to eq([ copy.holder ])
    expect(video.captions.reload).to contain_exactly(shown, hidden)
  end

  it "copies both captions of a language when its owner named one read from the video after adding the other" do
    video = recording
    unnamed = caption_on(video, said: "Planted", language: nil, track: 0, shown: false)
    caption_on(video, said: "Hello")
    unnamed.show_caption!(true, by: video.uploader, language: "en")

    copy = copy_of(video)

    expect(copy.captions.reload.map { it.file.download[/Hello|Planted/] }).to eq(%w[Planted Hello])
  end

  it "leaves behind a caption that failed, and every child that is no caption" do
    video = recording
    caption_on(video, said: "")
    video.children.create!(kind: "image", slot: "poster", state: "ready", uploader: video.uploader, workspace: video.workspace)

    expect(copy_of(video).children).to be_empty
  end

  it "replaces a copied caption when the copy's owner adds one in its language" do
    video = recording
    caption_on(video, said: "Hello")
    copy = copy_of(video)

    newer = caption_on(copy, said: "Corrected")

    expect(copy.captions.reload).to contain_exactly(newer)
  end

  it "copies the transcript, and a later edit of either leaves the other as it was" do
    interview = recording(kind: "audio")
    interview.write_transcript!("<p><strong>Ana:</strong> Hello.</p>", by: interview.uploader)

    copy = copy_of(interview)
    interview.write_transcript!("<p>Changed</p>", by: interview.uploader)

    expect(StoredFile.find(copy.id).transcript.body.to_html).to eq("<p><strong>Ana:</strong> Hello.</p>")
    expect(StoredFile.find(interview.id).transcript.to_plain_text).to eq("Changed")
  end

  it "gives the copy of a recording without a transcript no empty one" do
    copy = copy_of(recording(kind: "audio"))

    expect(ActionText::RichText.where(record: copy)).to be_empty
  end
end
