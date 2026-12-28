require "rails_helper"

RSpec.describe LongerVideoRequest do
  include StoredFileFixtures

  def approved(**attributes)
    switch_longer_videos_on
    create(:longer_video_request, :approved, **attributes)
  end

  def video_by(request, state: "waiting")
    create(:stored_file, kind: "video", uploader: request.user, workspace: request.workspace, state: state)
  end

  def usable(request) = described_class.usable_by(request.user, request.workspace)

  it "takes its ceilings from the settings file, so raising one there is the whole change" do
    switch_longer_videos_on(minutes: 90, megabytes: 1000)
    two_hours = build(:longer_video_request, seconds: 120.minutes.to_i, bytes: 2000.megabytes)

    expect(two_hours).not_to be_valid
    expect(two_hours.errors.attribute_names).to contain_exactly(:seconds, :bytes)
    switch_longer_videos_on(minutes: 120, megabytes: 2000)
    expect(two_hours).to be_valid
  end

  it "is ready to use from a yes until it lapses, by that person in that community alone" do
    request = approved
    elsewhere = create(:workspace)

    expect(usable(request)).to eq(request)
    expect(described_class.usable_by(request.user, elsewhere)).to be_nil
    expect(described_class.usable_by(create(:user), request.workspace)).to be_nil
    travel_to(15.days.from_now) { expect(usable(request)).to be_nil }
  end

  it "is not ready while it waits, once declined, or while asking is switched off" do
    switch_longer_videos_on
    waiting = create(:longer_video_request)
    declined = create(:longer_video_request).tap { it.decline!(by: create(:user, :operator)) }
    ready = create(:longer_video_request, :approved)

    expect([ usable(waiting), usable(declined) ]).to all(be_nil)
    switch_longer_videos_on(enabled: false)
    expect(usable(ready)).to be_nil
  end

  it "allows one video, giving way to another try while the first has come to nothing" do
    request = approved
    dropped = video_by(request)
    second = video_by(request)

    expect(request.use_for!(dropped)).to be(true)
    expect(usable(request).use_for!(second)).to be(true)
    second.update_columns(state: "processing")

    expect([ dropped, second ].map { it.reload.longer_video? }).to eq([ false, true ])
    expect(usable(request)).to be_nil
    expect(request.reload.use_for!(dropped)).to be(false)
  end

  it "answers once, whoever answers first, and tells the person" do
    switch_longer_videos_on
    operator = create(:user, :operator)
    request = create(:longer_video_request)

    expect(request.approve!(by: operator)).to be_truthy
    expect(described_class.find(request.id).decline!(by: create(:user, :operator))).to be_falsey

    expect(request.reload).to have_attributes(decided_by: operator, declined_at: nil)
    expect(request.user.notifications.map(&:message)).to eq([ I18n.t("notifications.longer_video_answered.approved", workspace_name: request.workspace.name) ])
  end

  it "tells every site admin when someone asks, and keeps the record out of the community's own log" do
    switch_longer_videos_on
    operator = create(:user, :operator)
    community_admin = create(:user)

    request = create(:longer_video_request)

    expect(operator.notifications.sole.message)
      .to eq(I18n.t("notifications.longer_video_asked.message", user_name: request.user.full_name, workspace_name: request.workspace.name))
    expect(community_admin.notifications).to be_empty
    expect(request.activities.sole).to have_attributes(action: "longer_video_request.created", visibility: "admin", workspace_id: nil)
  end

  it "keeps the note encrypted" do
    request = create(:longer_video_request, note: " The spring concert ")

    stored = described_class.connection.select_value("SELECT note FROM longer_video_requests WHERE id = #{request.id}")

    expect(request.reload.note).to eq("The spring concert")
    expect(stored).not_to include("concert")
  end

  it "goes after 180 days, and leaves the video it allowed" do
    old = create(:longer_video_request, :approved, created_at: 181.days.ago)
    video = video_by(old)
    old.update_columns(stored_file_id: video.id)
    recent = create(:longer_video_request)

    LongerVideoRequestSweepJob.perform_now

    expect(described_class.all).to contain_exactly(recent)
    expect(StoredFile.exists?(video.id)).to be(true)
  end
end
