require "rails_helper"

RSpec.describe "Identity picker errors", type: :system do
  def picker_error = "[data-identity-picker-target='error']"

  def good_picture = Rails.root.join("spec/fixtures/files/avatar.png")

  def not_a_picture = Rails.root.join("spec/fixtures/files/stored_files/sample.pdf")

  def with_oversized_picture
    Tempfile.create([ "oversized", ".png" ]) do |file|
      file.truncate(5.megabytes + 1)
      yield file.path
    end
  end

  def open_picker_for(user)
    sign_in_via_cookie(user)
    visit edit_settings_profile_path
    open_identity_picker
  end

  def choose_photo_source
    select_identity_source(I18n.t("identity_picker.sources.upload.title"))
    expect(page).to have_css("[data-controller~='identity-picker'] > [aria-live='polite']",
      text: I18n.t("identity_picker.sources.upload.title"), visible: :all)
  end

  def live_regions_saying(message)
    page.evaluate_script(<<~JS, message)
      [...document.querySelectorAll("dialog[open] :is([aria-live], [role='alert'], [role='status'])")]
        .filter((region) => region.textContent.trim() === arguments[0]).length
    JS
  end

  def within_the_viewport?(selector)
    page.evaluate_script(<<~JS, selector)
      (() => {
        const box = document.querySelector(arguments[0]).getBoundingClientRect()
        return box.top >= 0 && box.bottom <= window.innerHeight
      })()
    JS
  end

  def choose_in_crop_view(path)
    find("[data-identity-picker-target='cropSection'] input[type='file']", visible: false).attach_file(path)
  end

  def answer_saves_with
    cdp_intercept(%r{/settings/avatar}) { |request| request.method == "PATCH" ? yield(request) : request.continue }
  end

  def close_the_dialog
    find("dialog[open] [data-action='click->modal#close']").click
  end

  def description_of(input_selector)
    page.evaluate_script(<<~JS, input_selector)
      document.getElementById(document.querySelector(arguments[0]).getAttribute("aria-describedby"))?.textContent.trim()
    JS
  end

  def refuse_pictures_over(bytes)
    config = StoredFiles.config.deep_dup.tap { it.image[:size] = bytes }
    allow(StoredFiles).to receive(:config).and_return(config)
  end

  def too_large_reason(model, attribute)
    ActiveModel::Error.new(model, attribute, :less_than_or_equal_to, count: "500 Bytes").full_message
  end

  def expect_the_reason_only_in_the_dialog(reason)
    expect(page).to have_css("dialog[open] #{picker_error}", text: reason)
    expect(live_regions_saying(reason)).to eq(1)
    expect(page).to have_no_css("#toast-cards, #toast-pills", text: reason, visible: :all)
  end

  def open_the_file_picker
    page.execute_script(<<~JS)
      document.querySelector("#identity-picker-hub input[type='file']").dispatchEvent(new MouseEvent("click", { bubbles: true }))
    JS
  end

  it "shows why a file over 5 MB was refused in the hub, says it once, and clears it when a good file is chosen" do
    message = I18n.t("identity_picker.js.file_too_large")
    open_picker_for(create(:user))
    choose_photo_source

    with_oversized_picture { |path| attach_identity_picker_file(path) }

    expect(page).to have_css(picker_error, text: message)
    expect(page).to have_css("#identity-picker-hub:not([hidden])")
    expect(live_regions_saying(message)).to eq(1)
    expect(description_of("#identity-picker-hub input[type='file']")).to eq(message)

    attach_identity_picker_file(good_picture)

    expect(page).to have_no_css(picker_error)
    wait_for_crop_view
  end

  it "shows why a file that is not a picture was refused" do
    open_picker_for(create(:user))
    choose_photo_source

    attach_identity_picker_file(not_a_picture)

    expect(page).to have_css(picker_error, text: I18n.t("identity_picker.js.invalid_type"))
  end

  it "shows a refusal inside the crop view and says it once" do
    message = I18n.t("identity_picker.js.file_too_large")
    open_picker_for(create(:user, :with_avatar))
    enter_crop_view

    with_oversized_picture { |path| choose_in_crop_view(path) }

    expect(page).to have_css(picker_error, text: message)
    expect(page).to have_css("[data-identity-picker-target='cropSection']:not([hidden])")
    expect(live_regions_saying(message)).to eq(1)
    expect(description_of("[data-identity-picker-target='cropSection'] input[type='file']")).to eq(message)
  end

  [ 422, 500 ].each do |status|
    it "shows a save the server refused with #{status}, in view on a short screen" do
      open_picker_for(create(:user))
      choose_photo_source
      upload_photo(good_picture)
      answer_saves_with { |request| request.respond(responseCode: status, body: "") }

      with_viewport(390, 700) do
        click_button I18n.t("identity_picker.save_crop")

        expect(page).to have_css(picker_error, text: I18n.t("identity_picker.js.upload_failed"))
        expect(within_the_viewport?(picker_error)).to be true
      end
    end
  end

  it "shows the server's reason for refusing an avatar inside the dialog, and says it once" do
    user = create(:user)
    refuse_pictures_over(500)
    open_picker_for(user)
    choose_photo_source
    upload_photo(good_picture)

    click_button I18n.t("identity_picker.save_crop")

    expect_the_reason_only_in_the_dialog(too_large_reason(user, :avatar_original))
  end

  it "shows the server's reason for refusing a workspace logo inside the dialog, and says it once" do
    owner = create(:user)
    workspace = create(:workspace)
    create(:membership, :owner, user: owner, workspace: workspace)
    refuse_pictures_over(500)
    sign_in_via_cookie(owner)
    visit edit_workspace_path(workspace)
    open_identity_picker
    upload_photo(good_picture)

    click_button I18n.t("identity_picker.save_crop")

    expect_the_reason_only_in_the_dialog(too_large_reason(workspace, :logo_original))
  end

  it "shows a save that never reached the server and clears it the moment the next save starts" do
    mode = :refuse
    release = false
    open_picker_for(create(:user))
    choose_photo_source
    upload_photo(good_picture)
    answer_saves_with do |request|
      next request.abort if mode == :refuse

      deadline = Time.current + 10
      sleep 0.05 until release || Time.current > deadline
      request.continue
    end

    click_button I18n.t("identity_picker.save_crop")
    expect(page).to have_css(picker_error, text: I18n.t("identity_picker.js.upload_failed_network"))

    mode = :hold
    click_button I18n.t("identity_picker.save_crop")
    expect(page).to have_no_css(picker_error)
    release = true
    wait_for_hub_view
  end

  it "shows nothing stale when the dialog is closed from the hub and reopened" do
    open_picker_for(create(:user))
    choose_photo_source
    attach_identity_picker_file(not_a_picture)
    expect(page).to have_css(picker_error, text: I18n.t("identity_picker.js.invalid_type"))

    close_the_dialog
    expect(page).to have_no_css("dialog[open]")
    open_identity_picker

    expect(page).to have_no_css(picker_error)
  end

  it "refuses the same file again, and says so again" do
    message = I18n.t("identity_picker.js.file_too_large")
    open_picker_for(create(:user))
    choose_photo_source

    with_oversized_picture do |path|
      attach_identity_picker_file(path)
      expect(page).to have_css(picker_error, text: message)

      open_the_file_picker
      expect(page).to have_no_css(picker_error)

      attach_identity_picker_file(path)
      expect(page).to have_css(picker_error, text: message)
      expect(live_regions_saying(message)).to eq(1)
    end
  end
end
