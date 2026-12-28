require "rails_helper"

# The editor reads a video's length before sending it, and offers to ask. See /docs/developer/longer-videos.
RSpec.describe "Adding a video past the usual length", type: :system, community_members: true, taking_part: true do
  # The community's own limit is a second unless said, so a two-second clip is a long one.
  def writing(seconds: 1)
    community = lakeside
    community.update!(file_limits: { "video" => { "seconds" => seconds } })
    member = member_in(community)
    sign_in_via_form(member)
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    [ community, member ]
  end

  def clip
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    path = File.join(Dir.mktmpdir, "concert.webm")
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=10:duration=2", "-c:v", "libvpx", path, exception: true)
    path
  end

  def add_video(path)
    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.video")).click
    find("[data-memory-add-target='picker']", visible: :all).set(path)
  end

  def refusal = find("[data-editor-messages-target='status']")

  it "says so before anything is sent, and leads to asking, with the length and size filled in" do
    switch_longer_videos_on
    writing

    add_video clip

    expect(refusal).to have_text("concert.webm is 1 minute long")
    expect(StoredFile.count).to eq(0)
    expect_aaa_in_both_themes
    asking = window_opened_by { click_link I18n.t("longer_videos.ask") }
    within_window asking do
      expect(page).to have_css("dd", text: "1 minute")
      expect_aaa_in_both_themes
      fill_in I18n.t("workspaces.longer_video_requests.new.note_label"), with: "The spring concert"
      click_button I18n.t("workspaces.longer_video_requests.new.submit")
      expect(page).to have_css("h1", text: I18n.t("workspaces.longer_video_requests.show.waiting"))
      expect_aaa_in_both_themes
    end
    expect(LongerVideoRequest.sole).to have_attributes(seconds: 2, note: "The spring concert")
  end

  it "says so and offers nothing while asking is off" do
    writing

    add_video clip

    expect(refusal).to have_text("concert.webm is 1 minute long")
    expect(page).to have_no_link(I18n.t("longer_videos.ask"))
  end

  it "takes a video within the length into the words" do
    writing(seconds: 60)

    add_video clip

    expect(page).to have_css("lexxy-editor .attachment", text: I18n.t("workspaces.memories.editor.shown_as.video"), wait: 10)
  end

  it "takes the longer one once the site admins have said yes" do
    switch_longer_videos_on
    community, member = writing
    create(:longer_video_request, :approved, user: member, workspace: community)
    page.refresh

    click_button form_text("add.button")
    expect(page).to have_text(form_text("add.recording_hint", minutes: 90, size: "1000 MB"))
    find("[role='menuitem']", text: form_text("add.video")).click
    find("[data-memory-add-target='picker']", visible: :all).set(clip)

    expect(page).to have_css("lexxy-editor .attachment", text: I18n.t("workspaces.memories.editor.shown_as.video"), wait: 10)
  end

  it "lets a site admin answer from the list" do
    switch_longer_videos_on
    request = create(:longer_video_request)
    sign_in_via_form(create(:user, :operator))
    visit operations_longer_video_requests_path

    expect_aaa_in_both_themes
    click_button I18n.t("operations.longer_video_requests.index.approve_aria_label", name: request.user.full_name)

    expect(page).to have_text(I18n.t("operations.longer_video_requests.approvals.create.success"))
    expect(page).to have_css("td", text: I18n.t("operations.longer_video_requests.index.status.approved"))
  end
end
