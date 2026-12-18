require "rails_helper"

RSpec.describe "Identity picker crop zoom", type: :system do
  def move_zoom_slider_to(position)
    page.execute_script(<<~JS, position)
      const slider = document.querySelector("[data-image-cropper-target='slider']")
      slider.value = arguments[0]
      slider.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def zoom_slider_valuetext
    find_field(I18n.t("identity_picker.zoom_aria_label"))["aria-valuetext"]
  end

  it "gives the slider the percentage it shows and leaves the live region to the keys" do
    sign_in_via_cookie(create(:user, :with_avatar))
    visit edit_settings_profile_path
    open_identity_picker
    enter_crop_view
    expect(zoom_slider_valuetext).to eq("100%")

    move_zoom_slider_to(50)

    expect(page).to have_css("[data-image-cropper-target='zoomPercent']", exact_text: "173%")
    expect(zoom_slider_valuetext).to eq("173%")
    expect(page).to have_css("[data-image-cropper-target='liveRegion']",
      exact_text: I18n.t("identity_picker.js.cropper_ready"), visible: :all)

    click_button I18n.t("identity_picker.reset_crop")

    expect(page).to have_css("[data-image-cropper-target='zoomPercent']", exact_text: "100%")
    expect(zoom_slider_valuetext).to eq("100%")
  end

  it "announces the zoom when the plus key changes it" do
    sign_in_via_cookie(create(:user, :with_avatar))
    visit edit_settings_profile_path
    open_identity_picker
    enter_crop_view

    find("[data-image-cropper-target='container']").send_keys("+")

    expect(page).to have_css("[data-image-cropper-target='liveRegion']",
      exact_text: I18n.t("identity_picker.js.zoom_announce", percent: 106), visible: :all)
    expect(zoom_slider_valuetext).to eq("106%")
  end

  it "zooms the image on the first slider move once the crop view is ready" do
    sign_in_via_cookie(create(:user, :with_avatar))
    visit edit_settings_profile_path
    open_identity_picker
    enter_crop_view

    scales = page.evaluate_script(<<~JS)
      (() => {
        const scale = () => new DOMMatrix(getComputedStyle(document.querySelector("cropper-image")).transform).a
        const before = scale()
        const slider = document.querySelector("[data-image-cropper-target='slider']")
        slider.value = 50
        slider.dispatchEvent(new Event("input", { bubbles: true }))
        return [before, scale()]
      })()
    JS

    expect(scales.last / scales.first).to be_within(0.01).of(Math.sqrt(3))
  end

  it "leaves the zoom slider's value to the native control" do
    sign_in_via_cookie(create(:user, :with_avatar))
    visit edit_settings_profile_path
    open_identity_picker
    enter_crop_view

    expect(page).to have_css("input[type='range'][data-image-cropper-target='slider'][aria-label]")
    expect(page).to have_no_css("[data-image-cropper-target='slider'][aria-valuenow]")
    expect(page).to have_no_css("[data-image-cropper-target='slider'][aria-valuemin], [data-image-cropper-target='slider'][aria-valuemax]")
  end
end
