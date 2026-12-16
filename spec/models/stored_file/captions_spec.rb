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
end
