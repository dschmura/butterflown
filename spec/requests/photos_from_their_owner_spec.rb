require "rails_helper"

# A memory's photo and its original come from its contributor's own record of it, whatever files the memory's part still holds.
RSpec.describe "A memory's photo, from its contributor's own record", :photos, type: :request, community_members: true do
  include PhotoHelpers

  # Only the person's own record holds the files.
  def shared_photo(community, by:, **)
    photo_on(create(:memory, workspace: community, author: by, visibility: "community"), by: by, **).tap do |part|
      ActiveStorage::Attachment.where(record_type: "MemoryResource", record_id: part.id).delete_all
    end
  end

  # As one added while a deploy was switching over: no record until it is next saved.
  def without_a_record(part)
    own = part.photo_id
    part.update_columns(photo_id: nil)
    Photo.find(own).destroy!
    part
  end

  it "shows on the memory's page and in the community, and is served to someone who can see it" do
    community = create(:workspace, max_members: 20)
    photo = shared_photo(community, by: member_in(community))
    sign_in(member_in(community))

    pages = [ workspace_memory_path(community, photo.memory), workspace_path(community) ].map do |path|
      get path
      response.body.include?(memory_photo_path(photo))
    end
    get memory_photo_path(photo)

    expect(pages).to eq([ true, true ])
    expect(response).to have_http_status(:ok)
    expect(response.body).to eq(photo.owned_photo.image.download)
  end

  it "is still refused to someone who can't see the memory" do
    community = create(:workspace, max_members: 20)
    photo = shared_photo(community, by: member_in(community))
    photo.memory.update!(visibility: "only_me")
    sign_in(member_in(community))

    get memory_photo_path(photo)

    expect(response).to have_http_status(:not_found)
  end

  it "gives the original to its contributor alone, and not while moderation hides the photo" do
    community = create(:workspace, max_members: 20)
    contributor = member_in(community)
    photo = shared_photo(community, by: contributor)
    asked_by = lambda do |user|
      sign_in(user)
      get memory_photo_original_path(photo)
      [ response.status, response.body.b == jpeg_with_location ]
    end

    expect(asked_by.call(contributor)).to eq([ 200, true ])
    expect(asked_by.call(member_in(community))).to eq([ 404, false ])

    photo.update_columns(hidden_at: Time.current)
    expect(asked_by.call(contributor)).to eq([ 404, false ])
  end

  it "keeps showing a photo that has no record yet, with its original" do
    community = create(:workspace, max_members: 20)
    contributor = member_in(community)
    photo = without_a_record(photo_on(create(:memory, workspace: community, author: contributor, visibility: "community"), by: contributor))
    sign_in(contributor)

    answers = [ memory_photo_path(photo), memory_photo_original_path(photo) ].map { |path| get(path).then { response.status } }

    expect(answers).to eq([ 200, 200 ])
  end

  it "counts an unreadable original once, with a record or without" do
    community = create(:workspace, max_members: 20)
    contributor = member_in(community)
    photo_on(create(:memory, workspace: community, author: contributor, visibility: "community"), by: contributor)
    without_a_record(photo_on(create(:memory, workspace: community, author: contributor, visibility: "community"), by: contributor))
    [ MemoryResource, Photo ].each { |kind| kind.where.not(original_key_fingerprint: nil).update_all(original_key_fingerprint: "gone") }

    expect(MemoryResource::Photo::Original.unreadable_count).to eq(2)
  end
end
