require "rails_helper"

RSpec.describe "Memory photos", :photos, type: :request, community_members: true do
  def status_for(photo:) = get(memory_photo_path(photo)).then { response.status }

  # The same URL answers 200 first, so each 404 below is the filter's doing.
  def refused_after(viewer:, photo:, &change)
    sign_in(viewer)
    expect(status_for(photo:)).to eq(200)

    change.call

    expect(status_for(photo:)).to eq(404)
  end

  it "serves a cleaned photo to someone who can see it, as a JPEG, sniffing off, cached by nobody" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    photo = photo_on(memory, by: author)

    sign_in(viewer)

    get memory_photo_path(photo)

    expect(response).to have_http_status(:ok)
    expect(response.headers["Content-Type"]).to eq("image/jpeg")
    expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
    expect(response.headers["Cache-Control"]).to include("private").and include("no-store")
    expect(response.headers["Cache-Control"]).not_to match(/public|max-age/)
    expect(response.headers["ETag"]).to be_nil
    expect(embedded_location?(response.body)).to be(false)
  end

  it "never sends the name of the file an anonymous author uploaded" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    photo = photo_on(memory, by: author, filename: "ana-ruiz-graduation.jpg")
    sign_in(member_in(community))

    get memory_photo_path(photo)

    expect(response.headers["Content-Disposition"]).to include("photo.jpg")
    expect(response.headers.to_h.to_s).not_to include("ana-ruiz")
  end

  describe "every hard filter, on a URL that worked a moment before" do
    it "takes a block by the author" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { Block.create!(workspace: community, blocker: author, blocked: viewer) }
    end

    it "takes the viewer hiding it for themselves" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { photo.hide_for!(viewer) }
    end

    it "takes moderation hiding it" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { photo.hide! }
    end

    it "takes the author narrowing the memory" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { memory.update!(visibility: "only_me") }
    end

    it "takes the community being suspended" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { community.update_column(:suspended_at, Time.current) }
    end

    it "takes the author being removed for cause" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      admin = member_in(community, :admin)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { community.memberships.find_by!(user: author).remove_for_cause!(by: admin, reason: "Threats") }
    end

    it "takes the photo being deleted" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { photo.destroy! }
    end

    it "takes the viewer being partway through joining, as every community page does" do
      community = create(:workspace, max_members: 20)
      author = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      photo = photo_on(memory, by: author)

      refused_after(viewer:, photo:) { community.memberships.find_by!(user: viewer).update!(joining_step: "guidelines") }
    end
  end

  it "answers someone who can't see it exactly as for one that doesn't exist" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    photo = photo_on(memory, by: author)

    photo
    memory.update!(visibility: "only_me")
    sign_in(viewer)

    get memory_photo_path(photo)
    hidden = response.status
    get memory_photo_path(id: 0)

    expect([ hidden, response.status ]).to eq([ 404, 404 ])
  end

  it "serves nothing that isn't a photo" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    sign_in(author)

    get memory_photo_path(memory.resources.first)

    expect(response).to have_http_status(:not_found)
  end

  it "asks someone signed out to sign in" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    photo = photo_on(memory, by: author)

    get memory_photo_path(photo)

    expect(response).to redirect_to(new_session_path)
  end
end
