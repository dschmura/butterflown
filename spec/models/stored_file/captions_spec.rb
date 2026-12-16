require "rails_helper"

RSpec.describe "StoredFile captions", type: :model do
  include ActiveJob::TestHelper

  def srt = "1\r\n00:00:01,000 --> 00:00:02,000\r\nHello.\r\n"

  def video(**attributes) = create(:stored_file, kind: "video", state: "ready", workspace: create(:workspace), **attributes)

  def caption_on(recording, bytes: srt, language: "en", **attributes)
    StoredFile.create_sealed!(StringIO.new(bytes), parent: recording, kind: "caption", state: "processing", workspace: recording.workspace,
      uploader: recording.uploader, edits: { "language" => language, "shown" => true }, **attributes)
  end

  it "makes an SRT ready as WebVTT, and keeps the SRT as its sealed original" do
    caption = caption_on(video)

    caption.process(caption.revision)

    expect(caption.reload).to have_attributes(state: "ready", original_content_type: "application/x-subrip", details: {}, width: nil)
    expect(caption.file.blob.content_type).to eq("text/vtt")
    expect(caption.file.download).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHello.\n")
    expect(caption.opened_original.read).to eq(srt)
    expect(caption.upload).not_to be_attached
  end

  it "records a WebVTT original as one, with a byte order mark or without" do
    vtt = "WEBVTT\n\n00:01.000 --> 00:02.000\nHi\n"
    recording = video

    types = [ vtt, "﻿#{vtt}" ].map do |bytes|
      caption_on(recording, bytes:).tap { it.process(it.revision) }.reload.original_content_type
    end

    expect(types).to eq([ "text/vtt", "text/vtt" ])
  end

  it "waits on the images' worker, not behind a recording" do
    caption = caption_on(video)

    expect { StoredFile::ProcessJob.perform_later(caption, caption.revision) }.to have_enqueued_job.on_queue("stored_files")
  end

  it "replaces the earlier caption in its language once it is ready, and leaves every other child" do
    recording = video
    poster = recording.children.create!(kind: "image", slot: "poster", state: "ready", uploader: recording.uploader, workspace: recording.workspace)
    english, spanish = %w[en es].map { |language| caption_on(recording, language:).tap { it.process(it.revision) } }
    newer = caption_on(recording)
    expect(recording.children.reload).to include(english)

    newer.process(newer.revision)

    expect(recording.children.reload).to contain_exactly(poster, spanish, newer)
  end

  it "keeps the earlier caption when the new one is refused" do
    recording = video
    earlier = caption_on(recording).tap { it.process(it.revision) }
    refused = caption_on(recording, bytes: "No cue here.")

    refused.process(refused.revision)

    expect(refused.reload).to have_attributes(state: "failed", failure: "not_allowed")
    expect(recording.children.reload).to contain_exactly(earlier, refused)
  end

  it "refuses a caption the workspace has turned off, for a recording whose holder keeps to its limits" do
    workspace = create(:workspace, file_limits: { "caption" => { "enabled" => false } })
    caption = caption_on(video(workspace:))

    caption.process(caption.revision)

    expect(caption.reload).to have_attributes(state: "failed", failure: "file_type_turned_off")
  end

  it "keeps an owner's file as the video's caption in that language, shown once it is ready" do
    recording = video

    expect { recording.replace_caption!(upload: StringIO.new(srt), language: "es-MX", by: recording.uploader) }.to have_enqueued_job(StoredFile::ProcessJob)

    expect(recording.captions.sole).to have_attributes(kind: "caption", state: "processing", label: "Español (México)", language: "es-MX",
                                                       edits: { "language" => "es-MX", "shown" => true }, uploader: recording.uploader, workspace: recording.workspace)
  end

  it "leaves one caption in a language once the second is ready" do
    recording = video

    perform_enqueued_jobs do
      recording.replace_caption!(upload: StringIO.new(srt.sub("Hello", "First")), language: "en", by: recording.uploader)
      recording.replace_caption!(upload: StringIO.new(srt.sub("Hello", "Second")), language: "en", by: recording.uploader)
    end

    expect(recording.captions.sole.file.download).to include("Second.")
  end

  it "shows a video's captions in the order they were added, and hides one its owner hides" do
    recording = video
    perform_enqueued_jobs do
      %w[es en].each { |language| recording.replace_caption!(upload: StringIO.new(srt), language:, by: recording.uploader) }
    end
    spanish, english = recording.captions.to_a
    expect(recording.player_children.captions).to eq([ spanish, english ])

    spanish.show_caption!(false, by: recording.uploader)

    expect(recording.player_children.captions).to eq([ english ])
    expect(spanish.reload.edits).to eq("language" => "es", "shown" => false)
  end

  it "takes a caption from its owner alone, whoever else may see the video" do
    recording = video
    recording.replace_caption!(upload: StringIO.new(srt), language: "en", by: recording.uploader)
    stranger = create(:user)

    expect { recording.replace_caption!(upload: StringIO.new(srt), language: "fr", by: stranger) }.to raise_error(StoredFile::NotOwner)
    expect { recording.captions.sole.show_caption!(false, by: stranger) }.to raise_error(StoredFile::NotOwner)
    expect(recording.captions.sole.edits["shown"]).to be(true)
  end

  it "refuses a language it does not list, a file that is no video, and a video still being prepared, storing nothing" do
    uploader = create(:user)
    refused = [ [ video(uploader:), "xx" ], [ video(uploader:), nil ], [ video(uploader:, kind: "image"), "en" ], [ video(uploader:, state: "processing"), "en" ] ]

    refused.each do |recording, language|
      expect { recording.replace_caption!(upload: StringIO.new(srt), language:, by: uploader) }.to raise_error(StoredFile::Captions::NotCaptionable)
    end

    expect(StoredFile.where(kind: "caption")).to be_empty
  end

  it "lists languages by tags a browser knows, each named once in its own language" do
    languages = StoredFile::Captions::LANGUAGES

    expect(languages.keys).to all(match(/\A[a-z]{2,3}(-([A-Z]{2}|[A-Z][a-z]{3}))?\z/))
    expect(languages.values.uniq).to eq(languages.values)
    expect(languages).to include(I18n.default_locale.to_s)
  end

  it "shows a caption with no language only once its owner names one from the list" do
    recording = video
    unnamed = caption_on(recording, language: nil).tap { |caption| caption.update!(edits: { "track" => 0, "shown" => false }) }

    [ nil, "xx" ].each do |language|
      expect { unnamed.show_caption!(true, by: recording.uploader, language:) }.to raise_error(StoredFile::Captions::NotCaptionable)
    end
    expect(unnamed.reload.edits["shown"]).to be(false)

    unnamed.show_caption!(true, by: recording.uploader, language: "fr")

    expect(unnamed.reload).to have_attributes(label: "Français", edits: { "track" => 0, "language" => "fr", "shown" => true })
  end

  it "keeps the language a caption has, whatever it is shown with" do
    recording = video
    english = caption_on(recording, label: "English")

    english.show_caption!(true, by: recording.uploader, language: "fr")

    expect(english.reload).to have_attributes(label: "English", language: "en")
  end
end
