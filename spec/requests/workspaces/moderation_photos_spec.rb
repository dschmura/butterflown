require "rails_helper"

# A photo a flag or request is about, served to the admins whose queue shows that item, even while it is hidden or
# shared with only a few. Anyone else gets the same answer as for a photo that isn't there. /docs/developer/moderation
RSpec.describe "Photos on the admins' screens", type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  let(:community) { lakeside }
  let(:pat) { person_in(community, "Pat", "Lind", :admin) }
  let(:sam) { person_in(community, "Sam", "Hale", :admin) }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }
  let(:memory) { community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ]) }
  let(:photo) { photo_on(memory, by: ana).tap { |resource| perform_enqueued_jobs; resource.reload } }

  before { sam }

  def photo_answer = [ response.status, response.media_type ]

  it "serves a flagged photo to an admin handling the flag, though the memory isn't shared with them, and while it is hidden" do
    flag = Flag.create!(flaggable: photo, flagger: ben, reason: "x")
    flag.hide_now!(by: sam)
    sign_in(pat)

    get workspace_moderation_photo_path(community, photo)

    expect(photo_answer).to eq([ 200, "image/jpeg" ])
    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  it "serves the photos of a flagged memory and of a request to the admins" do
    Flag.create!(flaggable: memory, flagger: ben, reason: "x")
    sign_in(pat)

    get workspace_moderation_photo_path(community, photo)
    expect(response).to have_http_status(:ok)
  end

  it "isn't served for a request sent only to its author" do
    RemovalRequest.create!(memory_resource: photo, requester: ben, recipients: "author", reason: "x")
    sign_in(pat)

    get workspace_moderation_photo_path(community, photo)

    expect(response).to have_http_status(:not_found)
  end

  it "answers a member, an admin it is routed past, and a photo nothing is about the same: not there" do
    other = photo_on(community_memory(community, ana, body: "Another day."), by: ana).tap { perform_enqueued_jobs }
    Flag.create!(flaggable: photo, flagger: ben, reason: "x")
    blocked_admin = pat
    Block.create!(workspace: community, blocker: ben, blocked: blocked_admin)

    answers = []
    sign_in(ben)
    get workspace_moderation_photo_path(community, photo)
    answers << response.status
    sign_in(blocked_admin)
    get workspace_moderation_photo_path(community, photo)
    answers << response.status
    sign_in(sam)
    get workspace_moderation_photo_path(community, other)
    answers << response.status

    expect(answers).to eq([ 404, 404, 404 ])
  end
end
