require "rails_helper"

RSpec.describe "Memory photo originals", :photos, type: :request, community_members: true do
  include PhotoHelpers

  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:contributor) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let(:photo) { photo_on(memory, by: contributor, bytes: heic_with_location, filename: "IMG_0042.HEIC", content_type: "image/heic") }

  # Not found, and nothing of the original in what is sent.
  def expect_nothing_given
    expect(response).to have_http_status(:not_found)
    expect(response.body).to be_empty
    expect(response.headers["Content-Disposition"]).to be_nil
    expect(response.headers["Content-Type"].to_s).not_to include("image/heic")
  end

  it "gives its contributor their original, byte for byte, as it came, cached by nobody" do
    sign_in(contributor)

    get memory_photo_original_path(photo)

    expect(response).to have_http_status(:ok)
    expect(response.body.b).to eq(heic_with_location)
    expect(response.headers["Content-Type"]).to eq("image/heic")
    expect(response.headers["Content-Disposition"]).to start_with("attachment").and include('filename="original.heic"')
    expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
    expect(response.headers["Cache-Control"]).to include("private").and include("no-store")
    expect(response.headers["ETag"]).to be_nil
  end

  it "still gives it to a contributor who has left the community" do
    photo
    community.memberships.find_by!(user: contributor).leave!
    sign_in(contributor)

    get memory_photo_original_path(photo)

    expect(response.body.b).to eq(heic_with_location)
  end

  it "refuses everyone else, as if it didn't exist: the memory's author, an admin, another member, an operator" do
    photo
    operator = create(:user, :operator)

    [ author, community_member(:admin), community_member, operator ].each do |someone|
      sign_in(someone)
      get memory_photo_original_path(photo)

      expect_nothing_given
    end
  end

  it "refuses its contributor while moderation has the photo hidden" do
    photo.hide!
    sign_in(contributor)

    get memory_photo_original_path(photo)

    expect_nothing_given
  end

  it "asks someone signed out to sign in" do
    get memory_photo_original_path(photo)

    expect(response).to redirect_to(new_session_path)
  end

  it "never reaches a contributor whose account is suspended" do
    photo
    sign_in(contributor)
    contributor.suspend!(by: create(:user, :operator))

    get memory_photo_original_path(photo)

    expect(response).to redirect_to(new_session_path)
    expect(response.body).not_to include(heic_with_location.byteslice(0, 16))
  end

  it "answers not found when the stored ciphertext was changed, and sends nothing of it" do
    sign_in(contributor)
    blob = photo.photo_original.blob
    tampered = blob.service.download(blob.key).dup
    tampered.setbyte(40, tampered.getbyte(40) ^ 0x01) # inside the ciphertext, past the 12-byte nonce and 16-byte tag
    blob.service.upload(blob.key, StringIO.new(tampered))

    get memory_photo_original_path(photo)

    expect_nothing_given
  end

  it "is never served by Active Storage's own routes, whoever asks" do
    sign_in(contributor)
    blob = photo.photo_original.blob

    get rails_service_blob_path(blob.signed_id, blob.filename)
    expect(response).to have_http_status(:not_found)
    get rails_service_blob_proxy_path(blob.signed_id, blob.filename)
    expect(response).to have_http_status(:not_found)
  end
end
