require "rails_helper"

RSpec.describe "Asking to add a longer video", type: :request, community_members: true, taking_part: true do
  def ask(community, **attributes)
    post workspace_longer_video_request_path(community),
         params: { longer_video_request: { seconds: 62.minutes.to_i, bytes: 700.megabytes, note: "The spring concert", **attributes } }
  end

  def upload(community, byte_size)
    post workspace_word_uploads_path(community), as: :json,
         params: { blob: { filename: "concert.mp4", byte_size: byte_size, checksum: Digest::MD5.base64digest("a file"), content_type: "video/mp4" } }
  end

  def signed_in_member(community, preset: :contributor)
    member_in(community, preset).tap { sign_in(it) }
  end

  it "sends the length, the size and the note to the site admins, and shows that it is waiting" do
    switch_longer_videos_on
    community = lakeside
    member = signed_in_member(community)

    ask(community)

    expect(LongerVideoRequest.sole).to have_attributes(user: member, workspace: community, seconds: 3720, bytes: 700.megabytes, note: "The spring concert")
    expect(flash[:notice]).to eq(I18n.t("workspaces.longer_video_requests.create.asked"))
    follow_redirect!
    expect(parsed_page.at_css("h1").text.strip).to eq(I18n.t("workspaces.longer_video_requests.show.waiting"))
  end

  it "shows what will be asked, worked out from the video" do
    switch_longer_videos_on
    community = lakeside
    signed_in_member(community)

    get new_workspace_longer_video_request_path(community, seconds: 3660, bytes: 700.megabytes)

    expect(parsed_page.css("dd").map { it.text.strip }).to eq([ "61 minutes", "700 MB" ])
  end

  it "asks once at a time" do
    switch_longer_videos_on
    community = lakeside
    signed_in_member(community)
    ask(community)

    expect { ask(community) }.not_to change(LongerVideoRequest, :count)
    get new_workspace_longer_video_request_path(community, seconds: 3660, bytes: 1)

    expect(response).to redirect_to(workspace_longer_video_request_path(community))
  end

  it "sends someone with no video, or one past the longest, back to pick another" do
    switch_longer_videos_on
    community = lakeside
    signed_in_member(community)

    [ {}, { bytes: 5, seconds: 91.minutes.to_i }, { bytes: 1001.megabytes }, { bytes: "lots" } ].each do |facts|
      get new_workspace_longer_video_request_path(community, **facts)

      expect(response).to redirect_to(workspace_path(community))
      expect(flash[:alert]).to eq(I18n.t("workspaces.longer_video_requests.new.not_a_video"))
    end
  end

  it "keeps the note when it is too long, and saves nothing" do
    switch_longer_videos_on
    community = lakeside
    signed_in_member(community)

    ask(community, note: "a" * 501)

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("textarea").text.strip).to eq("a" * 501)
    expect(LongerVideoRequest.count).to eq(0)
  end

  it "is refused while asking is off, or the community takes no video" do
    community = lakeside
    signed_in_member(community)

    ask(community)
    switch_longer_videos_on
    community.update!(file_limits: { "video" => { "enabled" => false } })
    ask(community)

    expect(LongerVideoRequest.count).to eq(0)
  end

  it "takes an upload over the usual size only with a yes, and marks the one it allowed" do
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    switch_longer_videos_on
    community = lakeside
    member = signed_in_member(community)

    upload(community, 700.megabytes)
    expect(response).to have_http_status(:unprocessable_content)
    request = create(:longer_video_request, :approved, user: member, workspace: community)
    upload(community, 1001.megabytes)
    expect(response).to have_http_status(:unprocessable_content)
    upload(community, 700.megabytes)

    expect(response).to have_http_status(:ok)
    expect(StoredFile.sole.longer_video).to be(true)
    expect(request.reload.stored_file).to eq(StoredFile.sole)
  end

  it "leaves the yes alone for a video of the usual size" do
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    switch_longer_videos_on
    community = lakeside
    request = create(:longer_video_request, :approved, user: signed_in_member(community), workspace: community)

    upload(community, 20.megabytes)

    expect(response).to have_http_status(:ok)
    expect(request.reload.stored_file).to be_nil
  end

  it "says what the answer was" do
    switch_longer_videos_on
    community = lakeside
    member = signed_in_member(community)
    show = "workspaces.longer_video_requests.show"
    request = create(:longer_video_request, user: member, workspace: community)

    headings = [ { approved_at: Time.current }, { approved_at: 15.days.ago }, { approved_at: nil, declined_at: Time.current } ].map do |answer|
      request.update_columns(**answer)
      get workspace_longer_video_request_path(community)
      parsed_page.at_css("h1").text.strip
    end

    expect(headings).to eq([ I18n.t("#{show}.ready"), I18n.t("#{show}.over"), I18n.t("#{show}.declined") ])
  end
end
