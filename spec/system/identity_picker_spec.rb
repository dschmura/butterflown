require "rails_helper"

RSpec.describe "Identity picker over sealed originals", type: :system do
  include ActiveJob::TestHelper

  def gps_photo = Rails.root.join("spec/fixtures/files/stored_files/gps.jpg")

  def gps_upload = Rack::Test::UploadedFile.new(gps_photo, "image/jpeg")

  describe "a user's avatar" do
    it "shows initials in the header until the crop is saved, then the browser-drawn crop while the original still processes" do
      user = create(:user)
      sign_in_via_cookie(user)
      visit edit_settings_profile_path
      expect(page).to have_css("#user_avatar_header", text: user.identity.initials)
      expect(page).to have_no_css("#user_avatar_header img")

      open_identity_picker
      upload_photo(gps_photo)
      simulate_crop_adjustment
      save_crop_and_return_to_hub

      expect(page).to have_css("#user_avatar_header img[src*='/rails/active_storage/']", wait: 10)
      user.reload
      expect(StoredFile.where(holder: user).pluck(:state)).to eq([ "processing" ])
      expect(user.avatar.blob.content_type).to eq("image/png")
    end

    it "re-crops from the cleaned copy through the files route once the original is ready, and its bytes carry no GPS" do
      user = create(:user)
      user.identity.apply(image: gps_upload, image_original: gps_upload)
      perform_enqueued_jobs(only: StoredFile::ProcessJob)
      sign_in_via_cookie(user)
      visit edit_settings_profile_path

      open_identity_picker
      enter_crop_view

      src = crop_view_image_src
      expect(src).to start_with("/files/")
      expect(src).not_to include("/rails/active_storage/")
      expect_cropper_image_loaded
      served = browser_fetch(src)
      expect(served["status"]).to eq(200)
      expect(StoredFile::Cleaning.metadata_free?(served["body"], served["type"])).to be(true)
    end

    it "re-crops from the current cropped picture while the original still processes" do
      user = create(:user)
      user.identity.apply(image: gps_upload, image_original: gps_upload)
      sign_in_via_cookie(user)
      visit edit_settings_profile_path

      open_identity_picker
      enter_crop_view

      expect(crop_view_image_src).to include(user.reload.avatar.blob.signed_id)
      expect_cropper_image_loaded
    end

    it "passes axe-core at WCAG 2.2 AAA in both themes with the cropper open on the cleaned copy" do
      user = create(:user)
      user.identity.apply(image: gps_upload, image_original: gps_upload)
      perform_enqueued_jobs(only: StoredFile::ProcessJob)
      sign_in_via_cookie(user)
      visit edit_settings_profile_path

      open_identity_picker
      enter_crop_view

      expect_aaa_in_both_themes(axe_options)
    end
  end

  describe "a workspace's logo" do
    it "lets a second admin re-crop from the cleaned copy without receiving the original" do
      owner = create(:user)
      admin = create(:user)
      workspace = create(:workspace)
      create(:membership, :owner, user: owner, workspace: workspace)
      create(:membership, :admin, user: admin, workspace: workspace)
      WorkspaceIdentity.new(workspace, by: owner).apply(image: gps_upload, image_original: gps_upload)
      perform_enqueued_jobs(only: StoredFile::ProcessJob)
      sign_in_via_cookie(admin)
      visit edit_workspace_path(workspace)

      open_identity_picker
      enter_crop_view

      src = crop_view_image_src
      expect(src).to start_with("/files/")
      expect_cropper_image_loaded
      expect(browser_fetch(src)["status"]).to eq(200)
      expect(browser_fetch("#{src}/original")["status"]).to eq(404)
      Capybara.using_session(:uploader) do
        sign_in_via_cookie(owner)
        visit edit_workspace_path(workspace)
        expect(browser_fetch("#{src}/original")["status"]).to eq(200)
      end
    end
  end
end
