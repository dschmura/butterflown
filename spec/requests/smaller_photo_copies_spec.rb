require "rails_helper"

RSpec.describe "Smaller copies of photos", :photos, type: :request, community_members: true do
  def large_photo_on(memory, by:, **attrs)
    photo_on(memory, by: by, bytes: with_location(Vips::Image.black(2400, 1200, bands: 3)).jpegsave_buffer, **attrs)
  end

  def pictures(selector) = Nokogiri::HTML(response.body).css(selector).map { it["src"] }

  def width_at(path) = get(path).then { Vips::Image.new_from_buffer(response.body, "").width }

  it "sends one of a memory's photo when asked, and the whole photo otherwise" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo = large_photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author)
    sign_in(member_in(community))

    expect(width_at(memory_photo_path(photo, size: "small"))).to eq(1200)
    expect(response.headers.to_h).to include("cache-control" => "private, no-store", "x-content-type-options" => "nosniff", "content-type" => "image/jpeg")
    expect(response.headers["Content-Disposition"]).to include("photo.jpg")
    expect(embedded_location?(response.body)).to be(false)
    expect(width_at(memory_photo_path(photo))).to eq(2400)
    expect(width_at(memory_photo_path(photo, size: "enormous"))).to eq(2400)
  end

  it "refuses one to anyone the photo is hidden from, even once it is made" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    photo = large_photo_on(memory, by: author)
    sign_in(viewer)
    expect(width_at(memory_photo_path(photo, size: "small"))).to eq(1200)

    memory.update!(visibility: "only_me")
    get memory_photo_path(photo, size: "small")

    expect(response).to have_http_status(:not_found)
  end

  it "sends a person one of their own photo, and nobody else" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    own = large_photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author).owned_photo
    sign_in(author)
    expect(width_at(photo_path(own, size: "small"))).to eq(1200)

    sign_in(member_in(community))
    get photo_path(own, size: "small")

    expect(response).to have_http_status(:not_found)
  end

  it "is refused by the stock routes, like the photo it was made from" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo = large_photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author)
    sign_in(author)
    get memory_photo_path(photo, size: "small")
    copy = photo.image.blob.variant_records.sole.image.blob

    get rails_service_blob_proxy_path(copy.signed_id, copy.filename)

    expect(response).to have_http_status(:not_found)
  end

  it "fills the feed and a memory's page, whose larger view keeps the whole photo" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    photo = photo_on(memory, by: author)
    small, whole = memory_photo_path(photo, size: "small"), memory_photo_path(photo)
    sign_in(author)

    get workspace_path(community)
    expect(pictures("[data-memory-card] img")).to include(small)

    get workspace_memory_path(community, memory)
    expect(pictures("[data-photo-viewer-target='slide'] img")).to eq([ whole ])
    expect(pictures("button[data-photo-viewer-index-param] img")).to eq([ small ])
  end
end
