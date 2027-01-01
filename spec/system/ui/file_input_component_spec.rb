# frozen_string_literal: true

require "rails_helper"

# Preview-host proof for the file_input show_selection mode: the render harness
# only sees the server-rendered Stimulus wiring — the pills, the list un-hiding,
# and the sr-only live-region announcement are all produced at runtime by the
# `file-input` controller, so this spec proves them in a real browser.
#
# Stable selectors: the component's own load-bearing data-file-input-target
# hooks (the Stimulus contract), not selectors invented for the test.
RSpec.describe "File input component selection display", type: :system do
  # Methods, not constants: describe-level constants land on Object (#607/#608).
  def preview
    "/rails/view_components/ui/file_input_component/show_selection"
  end

  def input_selector
    "input[data-file-input-target='input']"
  end

  def list_selector
    "ul[data-file-input-target='list']"
  end

  def status_selector
    "span[data-file-input-target='status']"
  end

  def avatar_fixture
    Rails.root.join("spec/fixtures/files/avatar.png").to_s
  end

  def bmp_fixture
    Rails.root.join("spec/fixtures/files/unfuzzed.bmp").to_s
  end

  # The status region is sr-only, so its text is read with `visible: :all` +
  # `text(:all)` (Capybara treats clipped-but-rendered elements as hidden).
  def status_text
    find(status_selector, visible: :all).text(:all).strip
  end

  describe "AAA accessibility" do
    it "passes AAA in both themes" do
      visit preview
      expect(page).to have_css("[data-controller='file-input']")

      scope = [ "[data-controller='file-input']" ]
      expect_aaa_in_both_themes(include: scope)
    end
  end

  describe "pictures of the chosen files" do
    it "shows an image and a name, and passes AAA in both themes" do
      visit "/rails/view_components/ui/file_input_component/with_pictures"

      attach_file "Photos", [ avatar_fixture, Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s ]

      expect(page).to have_css("li", text: "avatar.png")
      expect(page).to have_css("li", text: "sample.pdf")
      expect(page).to have_css("li img", count: 1)
      expect(page.evaluate_async_script("document.querySelector('li img').decode().then(() => arguments[0](true), () => arguments[0](false))")).to be(true)
      expect_aaa_in_both_themes(include: [ "body" ])
    end

    it "takes a removed file out of the field" do
      visit "/rails/view_components/ui/file_input_component/with_pictures"
      attach_file "Photos", [ avatar_fixture, bmp_fixture ]

      click_button "Remove avatar.png"

      expect(page).to have_no_css("li", text: "avatar.png")
      expect(page.evaluate_script("[...document.querySelector('input[type=file]').files].map((file) => file.name)")).to eq([ "unfuzzed.bmp" ])
    end
  end

  describe "a pasted file" do
    # The page gets the event a real paste sends, because a test can't fill the clipboard with a file.
    def paste(bytes, type)
      page.execute_script(<<~JS, Base64.strict_encode64(bytes), type)
        const data = new DataTransfer()
        data.items.add(new File([Uint8Array.from(atob(arguments[0]), (c) => c.charCodeAt(0))], "image", { type: arguments[1] }))
        document.body.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
      JS
    end

    it "is chosen and shown, and passes AAA in both themes" do
      visit "/rails/view_components/ui/file_input_component/with_paste"

      paste(File.binread(avatar_fixture), "image/png")

      expect(page).to have_css("li img")
      expect(page.evaluate_script("document.querySelector('input[type=file]').files.length")).to eq(1)
      expect_aaa_in_both_themes(include: [ "body" ])
    end

    it "is refused with a message when the field doesn't take its kind, and passes AAA in both themes" do
      visit "/rails/view_components/ui/file_input_component/with_paste"

      paste("hello", "text/plain")

      expect(page).to have_css("[role=alert]", text: UI::FileInputComponent::DEFAULT_SELECTION_LABELS.fetch(:refused))
      expect(page).to have_no_css("li")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  describe "selection display (file-input#update)" do
    it "shows one pill per selected file, un-hides the list, and announces the selection" do
      visit preview
      expect(page).to have_css(input_selector)
      expect(page).to have_css("#{list_selector}[hidden]", visible: :all)

      attach_file("demo_gallery[]", [ avatar_fixture, bmp_fixture ])

      within(list_selector) do
        expect(page).to have_css("li", count: 2)
        expect(page).to have_css("li", exact_text: "avatar.png")
        expect(page).to have_css("li", exact_text: "unfuzzed.bmp")
      end
      expect(page).to have_no_css("#{list_selector}[hidden]", visible: :all)
      expect(status_text).to eq("2 files selected: avatar.png, unfuzzed.bmp")
    end

    it "replaces the pills and announces the singular string on re-selection" do
      visit preview
      expect(page).to have_css(input_selector)

      attach_file("demo_gallery[]", [ avatar_fixture, bmp_fixture ])
      expect(page).to have_css("#{list_selector} li", count: 2)

      attach_file("demo_gallery[]", avatar_fixture)

      within(list_selector) do
        expect(page).to have_css("li", count: 1)
        expect(page).to have_css("li", exact_text: "avatar.png")
      end
      expect(status_text).to eq("1 file selected: avatar.png")
    end
  end
end
