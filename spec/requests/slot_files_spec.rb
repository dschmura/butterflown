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

  def file_path(workspace, holder, stored_file, slot: "photos") = test_holder_slot_file_path(workspace_slug: workspace.slug, test_holder_id: holder.id, slot:, id: stored_file.id)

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

  describe "moving" do
    it "moves a file, says where it is now, and goes back" do
      workspace, holder = signed_in_owner_and_holder
      first, second, third = photos(holder, 3)

      patch file_path(workspace, holder, third), params: { position: 1 }, headers: { "HTTP_REFERER" => "http://www.example.com/somewhere" }

      expect(response).to redirect_to("http://www.example.com/somewhere")
      expect(flash[:notice]).to eq(I18n.t("stored_files.set.moved", place: 2, count: 3))
      expect(holder.photos_files).to eq([ first, third, second ])
    end

    it "is a bad request with a place that is no number, or with nothing to change" do
      workspace, holder = signed_in_owner_and_holder
      photo = photos(holder, 1).first

      patch file_path(workspace, holder, photo), params: { position: "top" }
      expect(response).to have_http_status(:bad_request)

      patch file_path(workspace, holder, photo)
      expect(response).to have_http_status(:bad_request)
    end
  end

  describe "labelling" do
    it "saves a label the set lists, and clears one" do
      workspace, holder = signed_in_owner_and_holder
      photo = photos(holder, 1).first

      patch file_path(workspace, holder, photo), params: { label: "front" }
      expect(flash[:notice]).to eq("Label saved.")
      expect(photo.reload.label).to eq("front")

      patch file_path(workspace, holder, photo), params: { label: "" }
      expect(photo.reload.label).to be_nil
    end

    it "refuses any other, saying why" do
      workspace, holder = signed_in_owner_and_holder
      photo = photos(holder, 1).first

      patch file_path(workspace, holder, photo), params: { label: "sideways" }

      expect(flash[:alert]).to eq("Pick one of the labels listed.")
      expect(photo.reload.label).to be_nil
    end
  end

  it "removes a file and leaves the others" do
    workspace, holder = signed_in_owner_and_holder
    first, second = photos(holder, 2)

    delete file_path(workspace, holder, first)

    expect(flash[:notice]).to eq("That file is removed.")
    expect(holder.photos_files).to eq([ second ])
  end

  it "finds no file of another holder, of a slot that is no set, or of another workspace's holder" do
    workspace, holder = signed_in_owner_and_holder
    neighbour = photos(TestHolder.create!(workspace:), 1).first
    picture = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))
    foreign_holder = TestHolder.create!(workspace: create(:workspace))
    foreign = photos(foreign_holder, 1).first

    delete file_path(workspace, holder, neighbour)
    expect(response).to have_http_status(:not_found)
    delete file_path(workspace, holder, picture, slot: "picture")
    expect(response).to have_http_status(:not_found)
    delete file_path(workspace, foreign_holder, foreign)
    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))

    expect(StoredFile.where(id: [ neighbour, picture, foreign ]).count).to eq(3)
  end

  it "changes nothing for a member who may not edit the record" do
    workspace = create(:workspace)
    sign_in(add_member(workspace, role: :viewer).user)
    holder = TestHolder.create!(workspace:)
    first, second = photos(holder, 2)

    patch file_path(workspace, holder, second), params: { position: 0 }
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
    delete file_path(workspace, holder, first)
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))

    expect(holder.photos_files).to eq([ first, second ])
  end
end
