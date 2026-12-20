require "rails_helper"

RSpec.describe "Identity picker animated GIF warning", type: :system do
  def animated_gif = Rails.root.join("spec/fixtures/files/stored_files/two_frames.gif")

  def still_picture = Rails.root.join("spec/fixtures/files/avatar.png")

  def gif_warning = I18n.t("identity_picker.gif_static_warning")

  it "warns, as a note that is never announced, that an animated GIF crops to a still, and stops warning for a still picture" do
    sign_in_via_cookie(create(:user))
    visit edit_settings_profile_path
    open_identity_picker

    upload_photo(animated_gif)

    expect(page).to have_css("dialog[open] [role='note']:not([aria-live])", text: gif_warning)

    choose_in_crop_view(still_picture)

    expect(page).to have_no_css("dialog[open] [role='note']", text: gif_warning)
    expect(page).to have_css("dialog[open] [role='note']:not([aria-live])", text: gif_warning, visible: :hidden)

    choose_in_crop_view(animated_gif)

    expect(page).to have_css("dialog[open] [role='note']:not([aria-live])", text: gif_warning)
  end
end
