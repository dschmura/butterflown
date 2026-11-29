require "rails_helper"

# The template's sweep, held to what this app stores: memory photos beside avatars, logos and rich text.
RSpec.describe UnattachedBlobsSweepJob, "with this app's attachments", community_members: true do
  include ActiveJob::TestHelper
  include PhotoHelpers

  let(:community) { create(:workspace, max_members: 10) }

  def orphan(filename) = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("data"), filename: filename, content_type: "image/png")

  def sweep = perform_enqueued_jobs { described_class.perform_now }

  it "purges an old blob nothing is attached to, its file included" do
    old = travel_to(3.days.ago) { orphan("old.png") }

    sweep

    expect(ActiveStorage::Blob.exists?(old.id)).to be(false)
    expect(old.service.exist?(old.key)).to be(false)
  end

  it "leaves an unattached blob younger than its grace period, as a direct upload in flight is" do
    fresh = travel_to(1.day.ago) { orphan("in-flight.png") }

    sweep

    expect(ActiveStorage::Blob.exists?(fresh.id)).to be(true)
  end

  it "never touches an old blob attached anywhere: a memory photo, an avatar, a logo or rich text" do
    attached = travel_to(3.days.ago) do
      author = community_member
      photo = photo_on(create(:memory, workspace: community, author: author, visibility: "community"), by: author).photo.blob
      avatar = create(:user, :with_avatar).avatar.blob
      community.logo.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "logo.png", content_type: "image/png")
      embedded = orphan("embedded.png")
      ActionText::RichText.create!(record: community, name: "notes", body: ActionText::Content.new("").append_attachables(embedded))
      [ photo, avatar, community.logo.blob, embedded ]
    end
    expect(attached.map { |blob| blob.attachments.exists? }).to all(be(true))

    sweep

    expect(attached.map { |blob| ActiveStorage::Blob.exists?(blob.id) }).to eq([ true, true, true, true ])
    expect(attached.map { |blob| blob.service.exist?(blob.key) }).to all(be(true))
  end
end
