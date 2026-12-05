require "rails_helper"

# A photo an open item is about, served to the admins its queue shows it to, even hidden or shared with a few; anyone
# else, and anyone once it is answered, gets what a missing photo gets. /docs/developer/moderation
RSpec.describe "Photos on the admins' screens", type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  def photo_answer(id, community:) = get(workspace_moderation_photo_path(community, id)).then { response.status }

  it "serves a flagged photo to an admin handling the flag, though the memory isn't shared with them, and while it is hidden" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    flag_on(photo, by: ben).hide_now!(by: sam)
    sign_in(pat)

    get workspace_moderation_photo_path(community, photo)

    expect([ response.status, response.media_type ]).to eq([ 200, "image/jpeg" ])
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.headers["Content-Disposition"]).to include("photo.jpg")
    expect(response.headers["Content-Disposition"]).not_to include("ana-ruiz")
  end

  it "serves the photo of an open request to the admins about it" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    admin_request_on(photo, by: ben)
    sign_in(pat)

    expect(photo_answer(photo.id, community:)).to eq(200)
  end

  it "serves the author's own photo for a flag on the whole memory, never someone else's photo on it" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    flag_on(memory, by: ben)
    others = photo_on(memory, by: ben, filename: "dock.jpg").tap { perform_enqueued_jobs }
    sign_in(pat)

    expect([ photo_answer(photo.id, community:), photo_answer(others.id, community:) ]).to eq([ 200, 404 ])
  end

  it "isn't served for a request sent only to its author" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    RemovalRequest.create!(memory_resource: photo, requester: ben, recipients: "author", reason: "x")
    sign_in(pat)

    expect(photo_answer(photo.id, community:)).to eq(404)
  end

  it "stops being served once a request about it is answered" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    request = admin_request_on(photo, by: ben)
    sign_in(pat)
    expect(photo_answer(photo.id, community:)).to eq(200)

    request.decide!("kept", by: sam)

    expect(photo_answer(photo.id, community:)).to eq(404)
  end

  it "stops being served once the item is answered, the answer a photo that never was gets" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    flag = flag_on(photo, by: ben)
    sign_in(pat)
    expect(photo_answer(photo.id, community:)).to eq(200)

    flag.resolve!("kept", by: sam)

    expect([ photo_answer(photo.id, community:), photo_answer(MemoryResource.maximum(:id) + 1, community:) ]).to eq([ 404, 404 ])
  end

  it "answers a member, a guest, an admin it is routed past and a photo nothing is about alike; the signed-out sign in" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, visibility: "specific_people", person_ids: [ ben.id ])
    photo = photo_on(memory, by: ana, filename: "ana-ruiz-boathouse.jpg").tap { perform_enqueued_jobs }

    other = photo_on(community_memory(community, ana, body: "Another day."), by: ana).tap { perform_enqueued_jobs }
    flag_on(photo, by: ben)
    Block.create!(workspace: community, blocker: ben, blocked: pat)

    answers = [ ben, member_in(community, :viewer), pat ].map do |person|
      sign_in(person)
      photo_answer(photo.id, community:)
    end
    sign_in(sam)
    answers << photo_answer(other.id, community:)
    delete session_path

    expect(answers).to eq([ 404, 404, 404, 404 ])
    expect(get(workspace_moderation_photo_path(community, photo)).then { response.location }).to eq(new_session_url)
  end
end
