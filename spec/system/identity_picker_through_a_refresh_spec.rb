require "rails_helper"

RSpec.describe "Choosing a picture while the page refreshes itself", type: :system do
  include ActiveJob::TestHelper

  def picture(name) = Rails.root.join("spec/fixtures/files", name)

  def refresh_the_page
    page.execute_script(<<~JS)
      document.addEventListener("turbo:morph", () => { document.documentElement.dataset.refreshed = "" }, { once: true })
      Turbo.session.refresh(location.href)
    JS
    expect(page).to have_css("html[data-refreshed]", wait: 15)
    page.execute_script("delete document.documentElement.dataset.refreshed")
  end

  def store_logo(workspace, with:, by:)
    upload = Rack::Test::UploadedFile.new(picture(with), "image/jpeg")
    WorkspaceIdentity.new(workspace.reload, by: by).apply(image: upload, image_original: upload)
  end

  def known_picture_address = find("[data-controller~='identity-picker']")["data-identity-picker-original-url-value"]

  def replace_logo(workspace, with:, by:)
    store_logo(workspace, with: with, by: by)
    perform_enqueued_jobs(only: StoredFile::ProcessJob)
  end

  # The server gives a picture this address only once it has prepared it.
  def expect_the_prepared_picture_to_be_known(before)
    expect(page).to have_css("[data-identity-picker-original-url-value^='/files/']:not([data-identity-picker-original-url-value='#{before}'])", wait: 15)
  end

  def open_logo_dialog
    workspace = create(:workspace)
    owner = sign_in_new_owner_of(workspace)
    yield workspace, owner if block_given?
    visit edit_workspace_path(workspace)
    open_identity_picker
    [ workspace, owner ]
  end

  it "keeps a logo's crop whole, and it still saves" do
    workspace, = open_logo_dialog
    upload_photo(picture("avatar.png"))
    simulate_crop_adjustment

    refresh_the_page

    expect(page).to have_css("dialog:modal", text: I18n.t("identity_picker.adjust_workspace_logo"))
    expect(page).to have_css("dialog:modal cropper-canvas")
    expect(page).to have_no_css("#identity-picker-hub")
    save_crop_and_return_to_hub
    expect(workspace.reload.logo).to be_attached
  end

  it "keeps a profile picture's crop whole, and it still saves" do
    user = create(:user)
    sign_in_via_cookie(user)
    visit edit_settings_profile_path
    open_identity_picker
    upload_photo(picture("avatar.png"))

    refresh_the_page

    expect(page).to have_css("dialog:modal cropper-canvas")
    save_crop_and_return_to_hub
    expect(user.reload.avatar).to be_attached
  end

  it "goes back to the choices when the logo being cropped is replaced, and crops the new one next" do
    workspace, owner = open_logo_dialog { |shown, by| replace_logo(shown, with: "stored_files/gps.jpg", by: by) }
    enter_crop_view
    before = crop_view_image_src
    replace_logo(workspace, with: "stored_files/gps.jpg", by: owner)

    refresh_the_page
    expect_the_prepared_picture_to_be_known(before)
    wait_for_hub_view
    enter_crop_view
    expect(crop_view_image_src).to start_with("/files/")
    expect(crop_view_image_src).not_to eq(before)
    expect_cropper_image_loaded
  end

  it "keeps the crop of a replaced logo when the server finishes preparing that logo" do
    workspace, owner = open_logo_dialog { |shown, by| replace_logo(shown, with: "stored_files/gps.jpg", by: by) }
    enter_crop_view
    store_logo(workspace, with: "stored_files/gps.jpg", by: owner)
    refresh_the_page
    wait_for_hub_view
    enter_crop_view
    address_while_preparing = known_picture_address

    perform_enqueued_jobs(only: StoredFile::ProcessJob)
    refresh_the_page

    expect(page).to have_no_css("[data-identity-picker-original-url-value='#{address_while_preparing}']")
    expect(page).to have_css("dialog:modal cropper-canvas")
    click_button I18n.t("identity_picker.back_to_source")
    wait_for_hub_view
    enter_crop_view
    expect(crop_view_image_src).to start_with("/files/")
    expect_cropper_image_loaded
  end

  it "crops the replaced logo after a new picture is given up" do
    workspace, owner = open_logo_dialog { |shown, by| replace_logo(shown, with: "stored_files/gps.jpg", by: by) }
    enter_crop_view
    before = crop_view_image_src
    choose_in_crop_view(picture("avatar.png"))
    wait_for_crop_view
    replace_logo(workspace, with: "stored_files/gps.jpg", by: owner)

    refresh_the_page
    expect_the_prepared_picture_to_be_known(before)
    expect(page).to have_css("dialog:modal cropper-canvas")
    click_button I18n.t("identity_picker.back_to_source")
    wait_for_hub_view
    enter_crop_view
    expect(crop_view_image_src).to start_with("/files/")
    expect(crop_view_image_src).not_to eq(before)
    expect_cropper_image_loaded
  end

  it "keeps the focus on the reader's choice" do
    open_logo_dialog
    focus_first_source_card
    chosen = focused_text

    refresh_the_page

    expect(page).to have_css("dialog:modal #identity-picker-hub [role=radiogroup]")
    expect(focused_text).to eq(chosen)
  end

  it "shows the choices again after a refresh while the dialog was closed" do
    open_logo_dialog
    click_button I18n.t("modals.close")
    expect(page).to have_no_css("dialog[open]", visible: :all)

    refresh_the_page

    open_identity_picker
  end
end
