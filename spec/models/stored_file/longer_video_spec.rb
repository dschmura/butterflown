require "rails_helper"

# The real ffmpeg on short clips, with the community's usual limit brought down to a second.
RSpec.describe StoredFile, "a video past the usual length", media_tools: %w[ffmpeg ffprobe exiftool perl] do
  include StoredFileFixtures

  def two_seconds
    Dir.mktmpdir do |directory|
      path = File.join(directory, "clip.mp4")
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=64x36:r=10:d=2", "-pix_fmt", "yuv420p", path, exception: true)
      File.binread(path)
    end
  end

  def brief_community = create(:workspace, file_limits: { "video" => { "seconds" => 1 } })

  def processed(**attributes)
    stored_file, revision = processing_upload(two_seconds, kind: "video", **attributes)
    stored_file.process(revision)
    stored_file.reload
  end

  it "is refused without a yes, and prepared with one, which it uses up" do
    switch_video_on
    switch_longer_videos_on
    community = brief_community
    request = create(:longer_video_request, :approved, workspace: community)

    refused = processed(workspace: community)
    allowed = processed(workspace: community, uploader: request.user)

    expect(refused).to have_attributes(state: "failed", failure: "too_long", longer_video: false)
    expect(allowed).to have_attributes(state: "ready", longer_video: true)
    expect(request.reload.stored_file).to eq(allowed)
    expect(processed(workspace: community, uploader: request.user)).to have_attributes(state: "failed", failure: "too_long")
  end

  it "leaves the yes unused by a video within the usual length" do
    switch_video_on
    switch_longer_videos_on
    request = create(:longer_video_request, :approved)

    expect(processed(workspace: request.workspace, uploader: request.user)).to have_attributes(state: "ready", longer_video: false)
    expect(request.reload.stored_file).to be_nil
  end

  it "is still held to the longer limit" do
    switch_video_on
    switch_longer_videos_on(minutes: Rational(1, 60))
    request = create(:longer_video_request, :approved, seconds: nil, workspace: brief_community)

    expect(processed(workspace: request.workspace, uploader: request.user).failure).to eq("too_long")
  end

  it "gives a copy the same allowance, so cleaning it again never refuses it" do
    switch_video_on
    switch_longer_videos_on
    community = brief_community
    request = create(:longer_video_request, :approved, workspace: community)
    source = processed(workspace: community, uploader: request.user)

    copy = source.copy_for(holder: nil, workspace: community, by: request.user)

    expect(copy.longer_video).to be(true)
  end
end
