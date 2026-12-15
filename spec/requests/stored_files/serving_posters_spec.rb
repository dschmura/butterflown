require "rails_helper"

# A video's poster is its child: whoever may not see the video is refused the poster by its signed id too.
RSpec.describe "Serving a video's poster", type: :request do
  include StoredFileFixtures

  def video_with_poster
    workspace = create(:workspace)
    uploader = add_member(workspace).user
    holder = TestHolder.create!(workspace:)
    video = create(:stored_file, holder:, workspace:, uploader:, kind: "video", state: "ready", slot: "recording")
    [ video, ready_stored_file(parent: video, workspace:, uploader:, slot: "poster") ]
  end

  it "serves the poster to whoever may see the video" do
    video, poster = video_with_poster
    sign_in(video.uploader)

    get served_path(poster)

    expect(response).to have_http_status(:ok)
    expect(video.reload.poster).to eq(poster)
  end

  it "refuses the poster to a member of the video's workspace who may not see the video" do
    video, poster = video_with_poster
    sign_in(add_member(video.workspace).user)

    get served_path(poster)

    expect(response).to have_http_status(:not_found)
  end

  it "answers for the poster as for the video, never as for the poster's own record" do
    video, poster = video_with_poster
    someone_else = add_member(video.workspace).user
    poster.update!(uploader: someone_else)
    sign_in(someone_else)

    get served_path(poster)

    expect(response).to have_http_status(:not_found)
  end

  it "refuses the poster to the owner of another workspace" do
    _video, poster = video_with_poster
    sign_in_as_owner_of(create(:workspace))

    get served_path(poster)

    expect(response).to have_http_status(:not_found)
  end
end
