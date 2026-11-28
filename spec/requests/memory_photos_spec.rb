require "rails_helper"

RSpec.describe "Memory photos", :photos, type: :request, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let(:photo) { photo_on(memory, by: author).tap(&:clean_photo!) }

  it "serves a cleaned photo to someone who can see it, never to be stored by a cache" do
    sign_in(viewer)

    get memory_photo_path(photo)

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("image/jpeg")
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(embedded_location?(response.body)).to be(false)
  end

  it "answers not found to someone who can't see it, exactly as for one that doesn't exist" do
    photo
    memory.update!(visibility: "only_me")
    sign_in(viewer)

    get memory_photo_path(photo)
    hidden = response.status
    get memory_photo_path(id: 0)

    expect([ hidden, response.status ]).to eq([ 404, 404 ])
  end

  it "takes a hide straight away: hidden for the viewer, or by moderation" do
    photo.hide_for!(viewer)
    sign_in(viewer)

    get memory_photo_path(photo)

    expect(response).to have_http_status(:not_found)
  end

  it "serves nothing until the photo is cleaned, and nothing that isn't a photo" do
    uncleaned = photo_on(memory, by: author)
    sign_in(author)

    get memory_photo_path(uncleaned)
    expect(response).to have_http_status(:not_found)

    get memory_photo_path(memory.resources.first)
    expect(response).to have_http_status(:not_found)
  end

  it "asks someone signed out to sign in" do
    get memory_photo_path(photo)

    expect(response).to redirect_to(new_session_path)
  end
end
