require "rails_helper"

RSpec.describe StoredFile::Animation do
  include StoredFileFixtures

  def frames_in(attached) = Vips::Image.new_from_buffer(attached.download, "", n: -1).then { |image| image.get_typeof("n-pages").zero? ? 1 : image.get("n-pages") }

  def cleaned_again(stored_file)
    stored_file.reprocess!(by: stored_file.owner)
    stored_file.process(stored_file.reload.revision)
    stored_file.reload
  end

  it "keeps an animated image's moving copy beside its still" do
    stored_file = ready_stored_file("two_frames.gif", holder: create(:document))

    expect(stored_file.animation.content_type).to eq("image/webp")
    expect([ frames_in(stored_file.animation), frames_in(stored_file.file) ]).to eq([ 2, 1 ])
    expect(stored_file.details).to include("frame_count" => 2, "animated" => true)
    expect(stored_file).to be_animated
  end

  it "keeps none of a still image, and records no frames" do
    stored_file = ready_stored_file("gps.jpg", holder: create(:document))

    expect(stored_file.animation).not_to be_attached
    expect(stored_file.details.keys).not_to include("frame_count", "animated")
  end

  it "keeps none of an image its holder crops, such as a logo" do
    stored_file = ready_stored_file("two_frames.gif", holder: create(:workspace))

    expect(stored_file).not_to be_animated
    expect(stored_file.animation).not_to be_attached
  end

  it "keeps the still, and says the animation was left out, when its frames are over the pixel cap" do
    stored_file, revision = processing_upload(fixture_bytes("two_frames.gif"), holder: create(:document))
    allow(stored_file).to receive(:workspace_limit).and_call_original
    allow(stored_file).to receive(:workspace_limit).with(:image, :pixels).and_return(64 * 48)

    stored_file.process(revision)

    expect(stored_file.reload.state).to eq("ready")
    expect(stored_file.animation).not_to be_attached
    expect(stored_file).to be_animation_left_out
  end

  it "keeps the still, and reports why, when the moving copy can't be made" do
    allow(StoredFile::AnimationCleaning).to receive(:clean).and_raise(HotCell::TransientFailure, "the cell restarted")
    allow(Rails.error).to receive(:report)

    stored_file = ready_stored_file("two_frames.gif", holder: create(:document))

    expect(stored_file.state).to eq("ready")
    expect(stored_file).to be_animation_left_out
    expect(Rails.error).to have_received(:report).with(an_instance_of(HotCell::TransientFailure), hash_including(source: "stored_file.animation"))
  end

  it "drops the earlier moving copy when a clean of the same file makes none" do
    stored_file = ready_stored_file("two_frames.gif", holder: create(:document))
    earlier = stored_file.animation.blob
    allow(StoredFile::AnimationCleaning).to receive(:clean).and_raise(StoredFile::Cleaning::Refused, :too_many_pixels)

    perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { cleaned_again(stored_file) }

    expect(stored_file).not_to be_animated
    expect(stored_file.animation).not_to be_attached
    expect(ActiveStorage::Blob.exists?(earlier.id)).to be(false)
  end

  it "makes a copy of the file a moving copy of its own" do
    stored_file = ready_stored_file("two_frames.gif", holder: create(:document), workspace: create(:workspace))

    copy = stored_file.copy_for(holder: create(:document), workspace: stored_file.workspace, by: stored_file.uploader)
    copy.process(copy.revision)

    expect(copy.reload).to be_animated
    expect(copy.animation.blob).not_to eq(stored_file.animation.blob)
  end
end
