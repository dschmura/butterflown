require "rails_helper"

# The template's sweep, held to what this app stores: memory photos beside avatars, logos and rich text.
RSpec.describe UnattachedBlobsSweepJob, "with this app's attachments", community_members: true do
  include ActiveJob::TestHelper
  include PhotoHelpers

  def orphan(filename) = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("data"), filename: filename, content_type: "image/png")

  def sweep = perform_enqueued_jobs { described_class.perform_now }

  it "has a grace of 2 days" do
    grace = described_class::GRACE_PERIOD

    expect(grace).to eq(2.days)
  end

  it "purges an unattached blob exactly at the end of its grace, its file included, and not a second sooner" do
    grace = described_class::GRACE_PERIOD

    now = Time.current.change(usec: 0)
    due = travel_to(now - grace) { orphan("due.png") }
    not_yet = travel_to(now - grace + 1.second) { orphan("not-yet.png") }

    travel_to(now) { sweep }

    expect([ ActiveStorage::Blob.exists?(due.id), due.service.exist?(due.key) ]).to eq([ false, false ])
    expect(ActiveStorage::Blob.exists?(not_yet.id)).to be(true)
  end

  {
    "a memory photo" => lambda { |community|
      author = FactoryBot.create(:membership, workspace: community).user
      memory = FactoryBot.create(:memory, workspace: community, author: author, visibility: "community")
      MemoryResource.new(memory: memory, contributor: author, kind: "photo", alt_text: "x")
        .tap { |photo| photo.photo.attach(io: StringIO.new(Vips::Image.black(8, 8, bands: 3).jpegsave_buffer), filename: "p.jpg", content_type: "image/jpeg") }
        .tap(&:save!).photo.blob
    },
    "a memory photo's encrypted original" => lambda { |community|
      author = FactoryBot.create(:membership, workspace: community).user
      memory = FactoryBot.create(:memory, workspace: community, author: author, visibility: "community")
      MemoryResource.new(memory: memory, contributor: author, kind: "photo", alt_text: "x")
        .tap { |photo| photo.photo.attach(io: StringIO.new(Vips::Image.black(8, 8, bands: 3).jpegsave_buffer), filename: "p.jpg", content_type: "image/jpeg") }
        .tap(&:save!).photo_original.blob
    },
    "an avatar" => ->(_community) { FactoryBot.create(:user, :with_avatar).avatar.blob },
    "a logo" => lambda { |community|
      community.logo.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "logo.png", content_type: "image/png")
      community.logo.blob
    },
    "rich text" => lambda { |community|
      embedded = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("data"), filename: "embedded.png", content_type: "image/png")
      ActionText::RichText.create!(record: community, name: "notes", body: ActionText::Content.new("").append_attachables(embedded))
      embedded
    }
  }.each do |kind, attach|
    it "never touches an old blob attached as #{kind}, row or file" do
      community = create(:workspace, max_members: 10)
      grace = described_class::GRACE_PERIOD

      blob = travel_to((grace + 1.day).ago) { attach.call(community) }
      expect(blob.attachments).to exist

      sweep

      expect([ ActiveStorage::Blob.exists?(blob.id), blob.service.exist?(blob.key) ]).to eq([ true, true ])
    end
  end
end
