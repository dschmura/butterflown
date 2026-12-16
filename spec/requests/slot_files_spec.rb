require "rails_helper"

# The routes a holder's set shares, proven on TestHolder (spec/support/test_holders.rb): photos, three at most, labelled front or back.
RSpec.describe "The files of a set", type: :request do
  include StoredFileFixtures

  def signed_in_owner_and_holder
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    [ workspace, TestHolder.create!(workspace:) ]
  end

  def photos(holder, count)
    Array.new(count) { holder.add_to_photos!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user)) }
  end

  def photo_upload = Rack::Test::UploadedFile.new(StringIO.new(fixture_bytes("gps.jpg")), "image/jpeg", original_filename: "photo.jpg")

  def add_path(workspace, holder, slot = "photos") = test_holder_slot_upload_path(workspace_slug: workspace.slug, test_holder_id: holder.id, slot:)

  describe "adding" do
    it "puts the file last, with its label" do
      workspace, holder = signed_in_owner_and_holder
      earlier = photos(holder, 1)

      post add_path(workspace, holder), params: { file: photo_upload, label: "back" }

      expect(response).to redirect_to(root_path)
      expect(holder.photos_files.first(1)).to eq(earlier)
      expect(holder.photos_files.last).to have_attributes(state: "processing", label: "back", position: 1)
    end

    it "refuses a file past the limit and one with an unknown label, saying why and keeping nothing" do
      workspace, holder = signed_in_owner_and_holder
      full = TestHolder.create!(workspace:).tap { photos(it, 3) }

      expect { post add_path(workspace, full), params: { file: photo_upload } }.not_to change { [ StoredFile.count, ActiveStorage::Blob.count ] }
      expect(flash[:alert]).to start_with("There are already 3 files here")

      expect { post add_path(workspace, holder), params: { file: photo_upload, label: "sideways" } }.not_to change { [ StoredFile.count, ActiveStorage::Blob.count ] }
      expect(flash[:alert]).to eq("Pick one of the labels listed.")
    end
  end
end
