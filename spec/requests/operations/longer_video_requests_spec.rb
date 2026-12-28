require "rails_helper"

RSpec.describe "Operations longer video requests", type: :request do
  def signed_in_operator
    create(:user, :operator).tap { sign_in(it) }
  end

  it "answers 404 to anyone but a site admin, and changes nothing" do
    switch_longer_videos_on
    request = create(:longer_video_request)
    sign_in(create(:user))

    get operations_longer_video_requests_path
    listed = response.status
    post operations_longer_video_request_approval_path(request)
    approved = response.status
    post operations_longer_video_request_decline_path(request)

    expect([ listed, approved, response.status ]).to eq([ 404, 404, 404 ])
    expect(request.reload).to be_waiting
  end

  it "lists waiting requests first, with what was asked and nothing of the memory" do
    switch_longer_videos_on
    signed_in_operator
    create(:longer_video_request, :approved, created_at: 1.minute.from_now)
    waiting = create(:longer_video_request, note: "The spring concert", created_at: 1.day.ago)

    get operations_longer_video_requests_path

    first = Capybara.string(response.body).all("tbody tr").first.text
    expect(first).to include(waiting.user.full_name, waiting.workspace.name, "62 minutes", "700 MB", "The spring concert")
    expect(response.body).to include(I18n.t("operations.longer_video_requests.index.title"))
  end

  it "allows a request, and says so if it was already answered" do
    switch_longer_videos_on
    signed_in_operator
    request = create(:longer_video_request)

    post operations_longer_video_request_approval_path(request)
    expect(flash[:notice]).to eq(I18n.t("operations.longer_video_requests.approvals.create.success"))
    expect(request.reload.approved_at).to be_present
    post operations_longer_video_request_approval_path(request)
    expect(flash[:alert]).to eq(I18n.t("operations.longer_video_requests.approvals.create.already_answered"))
  end

  it "declines a request, and says so if it was already answered" do
    switch_longer_videos_on
    signed_in_operator
    request = create(:longer_video_request)

    post operations_longer_video_request_decline_path(request)
    expect(flash[:notice]).to eq(I18n.t("operations.longer_video_requests.declines.create.success"))
    expect(request.reload.declined_at).to be_present
    post operations_longer_video_request_decline_path(request)
    expect(flash[:alert]).to eq(I18n.t("operations.longer_video_requests.declines.create.already_answered"))
  end

  it "is in the navigation only while asking is on" do
    signed_in_operator
    link = %(href="#{operations_longer_video_requests_path}")

    get operations_users_path
    expect(response.body).not_to include(link)
    switch_longer_videos_on
    get operations_users_path

    expect(response.body).to include(link)
  end
end
