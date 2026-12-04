require "rails_helper"

# A photo an open item is about, served to the admins its queue shows it to, even hidden or shared with a few; anyone
# else, and anyone once it is answered, gets what a missing photo gets. /docs/developer/moderation
RSpec.describe "Photos on the admins' screens", type: :request, community_members: true, taking_part: true do
  include PhotoHelpers
  include_context "with a moderation cast"

  let(:memory) { community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ]) }
  let(:photo) { photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs } }

  def photo_answer(id) = get(workspace_moderation_photo_path(community, id)).then { response.status }

  it "serves a flagged photo to an admin handling the flag, though the memory isn't shared with them, and while it is hidden" do
    flag_on(photo, by: ben).hide_now!(by: sam)
    sign_in(pat)

    get workspace_moderation_photo_path(community, photo)

    expect([ response.status, response.media_type ]).to eq([ 200, "image/jpeg" ])
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.headers["Content-Disposition"]).to include("photo.jpg")
    expect(response.headers["Content-Disposition"]).not_to include("ana-ruiz")
  end

  it "serves the photo of an open request to the admins about it" do
    admin_request_on(photo, by: ben)
    sign_in(pat)

    expect(photo_answer(photo.id)).to eq(200)
  end

  it "serves the author's own photo for a flag on the whole memory, never someone else's photo on it" do
    flag_on(memory, by: ben)
    others = photo_on(memory, by: ben, filename: "dock.jpg").tap { perform_enqueued_jobs }
    sign_in(pat)

    expect([ photo_answer(photo.id), photo_answer(others.id) ]).to eq([ 200, 404 ])
  end

  it "isn't served for a request sent only to its author" do
    RemovalRequest.create!(memory_resource: photo, requester: ben, recipients: "author", reason: "x")
    sign_in(pat)

    expect(photo_answer(photo.id)).to eq(404)
  end

  it "stops being served once a request about it is answered" do
    request = admin_request_on(photo, by: ben)
    sign_in(pat)
    expect(photo_answer(photo.id)).to eq(200)

    request.decide!("kept", by: sam)

    expect(photo_answer(photo.id)).to eq(404)
  end

  it "stops being served once the item is answered, the answer a photo that never was gets" do
    flag = flag_on(photo, by: ben)
    sign_in(pat)
    expect(photo_answer(photo.id)).to eq(200)

    flag.resolve!("kept", by: sam)

    expect([ photo_answer(photo.id), photo_answer(MemoryResource.maximum(:id) + 1) ]).to eq([ 404, 404 ])
  end

  it "answers a member, a guest, an admin it is routed past and a photo nothing is about alike; the signed-out sign in" do
    other = photo_on(community_memory(community, ana, body: "Another day."), by: ana).tap { perform_enqueued_jobs }
    flag_on(photo, by: ben)
    Block.create!(workspace: community, blocker: ben, blocked: pat)

    answers = [ ben, member_in(community, :viewer), pat ].map do |person|
      sign_in(person)
      photo_answer(photo.id)
    end
    sign_in(sam)
    answers << photo_answer(other.id)
    delete session_path

    expect(answers).to eq([ 404, 404, 404, 404 ])
    expect(get(workspace_moderation_photo_path(community, photo)).then { response.location }).to eq(new_session_url)
  end
end
