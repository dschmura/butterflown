require "rails_helper"

RSpec.describe "Identity picker crop zoom", type: :system do
  def move_zoom_slider_to(position)
    page.document.synchronize(10) do
      page.execute_script(<<~JS, position)
        const slider = document.querySelector("[data-image-cropper-target='slider']")
        slider.value = arguments[0]
        slider.dispatchEvent(new Event("input", { bubbles: true }))
      JS
      shown = find("[data-image-cropper-target='zoomPercent']").text
      raise Capybara::ExpectationNotMet, "the zoom slider has not taken effect yet" if shown == "100%"
    end
  end

  it "announces the zoom it shows, at the slider's midpoint" do
    sign_in_via_cookie(create(:user, :with_avatar))
    visit edit_settings_profile_path
    open_identity_picker
    enter_crop_view

    move_zoom_slider_to(50)

    expect(page).to have_css("[data-image-cropper-target='zoomPercent']", exact_text: "173%")
    expect(page).to have_css("[data-image-cropper-target='liveRegion']",
      exact_text: I18n.t("identity_picker.js.zoom_announce", percent: 173), visible: :all)
  end
end
