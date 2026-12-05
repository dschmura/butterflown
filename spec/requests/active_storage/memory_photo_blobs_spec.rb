require "rails_helper"

# Active Storage's stock routes serve any blob by its signed id, checking nothing. A memory photo's blob is
# refused there, so a signed id that ever leaked can't route around MemoryPhotosController.
RSpec.describe "Active Storage's stock routes and memory photos", :photos, type: :request, community_members: true do
  it "refuses a memory photo's blob on the blob redirect and proxy routes" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo = photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author)
    blob = photo.photo.blob
    sign_in(author)

    get rails_service_blob_path(blob.signed_id, blob.filename)
    redirected = response.status
    get rails_service_blob_proxy_path(blob.signed_id, blob.filename)

    expect([ redirected, response.status ]).to eq([ 404, 404 ])
  end

  it "refuses its representations on both routes" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo = photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author)
    blob = photo.photo.blob
    sign_in(author)

    variation = ActiveStorage::Variation.encode(resize_to_limit: [ 8, 8 ])

    get rails_blob_representation_path(blob.signed_id, variation, blob.filename)
    redirected = response.status
    get rails_blob_representation_proxy_path(blob.signed_id, variation, blob.filename)

    expect([ redirected, response.status ]).to eq([ 404, 404 ])
  end

  it "still serves every other blob, an avatar's say" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    sign_in(author)

    author.avatar.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "a.png", content_type: "image/png")
    avatar = author.avatar.blob

    get rails_service_blob_proxy_path(avatar.signed_id, avatar.filename)

    expect(response).to have_http_status(:ok)
  end
end
