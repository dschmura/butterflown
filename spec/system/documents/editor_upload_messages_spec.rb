# frozen_string_literal: true

require "rails_helper"

# The editor reads its types and limits from the upload route; see /docs/developer/stored-files.
RSpec.describe "The document editor's upload messages", type: :system do
  include EditorFilePicks
  include StoredFileFixtures

  def new_document_form(file_limits: {})
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    user = create(:user)
    workspace = user.workspaces.sole
    workspace.update!(file_limits:)
    project = create(:project, workspace: workspace, created_by: user)
    sign_in_via_cookie(user)
    visit new_workspace_project_resource_path(workspace, project)
    expect(page).to have_css("lexxy-editor [contenteditable='true']")
  end

  def message_region = find("[data-controller~='editor-messages'] [role='status'][aria-live='polite']", visible: :all)

  # The sentence names the kinds a workspace takes, here all of them.
  def type_refusal(name, kinds: %w[image pdf audio video])
    phrase = kinds.map { I18n.t("stored_files.editor.kinds.#{it}") }.to_sentence(**I18n.t("stored_files.editor.kinds_sentence"))
    I18n.t("stored_files.editor.type_not_allowed", name:, phrase:)
  end

  def human_size(bytes) = ActiveSupport::NumberHelper.number_to_human_size(bytes)

  # The editor's value names an attachment by sgid only once its upload has finished.
  def expect_editor_value_to_hold_an_uploaded_file
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "no uploaded file in the editor's value yet" unless page.evaluate_script("document.querySelector('lexxy-editor').value").to_s.include?("sgid=")
    end
  end

  # Requests sent while a refusal showed and then a known-good control upload finished, so a late request is counted too.
  def requests_after_refusal_of(path, message)
    upload_requests do
      add_files_through_editor(path)
      expect(message_region).to have_text(message, exact: true)
      add_files_through_editor(Rails.root.join("spec/fixtures/files/avatar.png").to_s)
      expect_editor_value_to_hold_an_uploaded_file
    end
  end

  def with_file(name, bytes)
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.binwrite(path, "\0" * bytes)
      yield path
    end
  end

  # Requests the editor sent to the project upload route while the block ran.
  def upload_requests
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:controller] == "Workspaces::Projects::StoredFileUploadsController" }
    ActiveSupport::Notifications.subscribed(counter, "process_action.action_controller") { yield }
    count
  end

  it "refuses an image over the limit before it uploads, naming the file, its size and the limit" do
    new_document_form
    limit = StoredFiles.config.image[:size]
    expected = I18n.t("stored_files.editor.too_large_image", name: "IMG_1165.jpeg", size: human_size(limit + 1.megabyte),
                                                             limit: human_size(limit))

    requests = with_file("IMG_1165.jpeg", limit + 1.megabyte) do |path|
      upload_requests do
        add_files_through_editor(path)
        expect(message_region).to have_text(expected, exact: true)
      end
    end

    expect(requests).to eq(0)
    expect(page).to have_no_css("lexxy-editor figure.attachment")
  end

  it "refuses an SVG over the SVG limit with the SVG message, naming that limit, and sends nothing" do
    new_document_form
    limit = StoredFiles.config.svg[:size]
    expected = I18n.t("stored_files.editor.too_large_svg", name: "diagram.svg", size: human_size(limit + 1.megabyte),
                                                           limit: human_size(limit))

    requests = with_file("diagram.svg", limit + 1.megabyte) { |path| requests_after_refusal_of(path, expected) }

    expect(requests).to eq(1) # the control upload alone
    expect(page).to have_css("lexxy-editor figure.attachment", count: 1)
  end

  it "takes a 25 MB recording, which only the audio limit holds, without the image message" do
    new_document_form
    path_requests = with_file("standup.mp3", 25.megabytes) do |path|
      upload_requests do
        add_files_through_editor(path)
        expect(page).to have_css("lexxy-editor figure.attachment .attachment__name", text: "upload", exact_text: true)
      end
    end

    expect(path_requests).to eq(1)
    expect(message_region.text(:all)).to eq("")
  end

  # The limit is lowered to 1 MB so the file refused is small; the 100 MB default is the route's spec's to prove.
  it "refuses a recording over the audio limit before it uploads, with the audio message" do
    new_document_form(file_limits: { "audio" => { "size" => 1.megabyte } })
    expected = I18n.t("stored_files.editor.too_large_audio", name: "standup.mp3", size: human_size(2.megabytes), limit: human_size(1.megabyte))

    requests = with_file("standup.mp3", 2.megabytes) do |path|
      upload_requests do
        add_files_through_editor(path)
        expect(message_region).to have_text(expected, exact: true)
      end
    end

    expect(requests).to eq(0)
    expect(page).to have_no_css("lexxy-editor figure.attachment")
  end

  it "refuses a recording a browser declares as audio/wav over the audio limit, since the route maps that type" do
    new_document_form(file_limits: { "audio" => { "size" => 1.megabyte } })

    with_file("take.wav", 2.megabytes) do |path|
      add_files_through_editor(path)
      expect(message_region).to have_text(I18n.t("stored_files.editor.too_large_audio", name: "take.wav", size: human_size(2.megabytes), limit: human_size(1.megabyte)), exact: true)
    end
  end

  it "refuses a recording with its type's message when audio is turned off" do
    new_document_form(file_limits: { "audio" => { "enabled" => false } })

    with_file("standup.mp3", 1.kilobyte) do |path|
      add_files_through_editor(path)
      expect(message_region).to have_text(type_refusal("standup.mp3", kinds: %w[image pdf video]), exact: true)
    end
  end

  {
    "neither SVG value" => <<~JS,
      element.removeAttribute("data-editor-messages-svg-limit-value")
      element.removeAttribute("data-editor-messages-svg-limit-label-value")
    JS
    "a limit but no label" => 'element.removeAttribute("data-editor-messages-svg-limit-label-value")',
    "a zero limit" => 'element.setAttribute("data-editor-messages-svg-limit-value", "0")'
  }.each do |field, script|
    it "holds an SVG to the image limit when a fork's field passes #{field}, and never writes a blank limit" do
      new_document_form
      page.execute_script("const element = document.querySelector(\"[data-controller~='editor-messages']\"); #{script}")
      limit = StoredFiles.config.image[:size]
      expected = I18n.t("stored_files.editor.too_large_image", name: "diagram.svg", size: human_size(limit + 1.megabyte),
                                                               limit: human_size(limit))

      requests = with_file("diagram.svg", limit + 1.megabyte) { |path| requests_after_refusal_of(path, expected) }

      expect(requests).to eq(1) # the control upload alone
    end
  end

  it "uploads an SVG under the SVG limit" do
    new_document_form
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><rect width="4" height="4"/></svg>'

    requests = Dir.mktmpdir do |dir|
      path = File.join(dir, "mark.svg")
      File.write(path, svg)
      upload_requests do
        add_files_through_editor(path)
        expect_editor_value_to_hold_an_uploaded_file
        # The figure settles once the server's answer renames it, and only then is it read.
        expect(page).to have_no_css("lexxy-editor figure .attachment__name", text: "mark.svg")
        expect(page).to have_css("lexxy-editor figure.attachment--file[data-content-type='image/svg+xml'] .attachment__name", text: "upload", exact_text: true)
        expect(page).to have_no_css("lexxy-editor figure img")
      end
    end

    expect(requests).to eq(1)
    expect(page.evaluate_script("performance.getEntriesByType('resource').map((entry) => entry.name)")).to all(satisfy { |url| !url.end_with?("/preview") })
    expect(message_region.text(:all)).to eq("")
  end

  it "still uploads a PNG over the SVG limit, which only the image limit holds" do
    new_document_form
    bytes = File.binread(Rails.root.join("spec/fixtures/files/avatar.png"))
    padded = bytes + ("\0" * (StoredFiles.config.svg[:size] + 1.kilobyte))

    requests = Dir.mktmpdir do |dir|
      path = File.join(dir, "large.png")
      File.binwrite(path, padded)
      upload_requests do
        add_files_through_editor(path)
        expect_editor_value_to_hold_an_uploaded_file
      end
    end

    expect(requests).to eq(1)
    expect(message_region.text(:all)).to eq("")
  end

  it "never says a file just over the limit is the size of the limit" do
    new_document_form
    limit = StoredFiles.config.image[:size]

    with_file("IMG_1166.jpeg", limit + 1) do |path|
      add_files_through_editor(path)
      expect(message_region).to have_text("IMG_1166.jpeg")
    end

    expect(message_region.text(:all)).not_to include("is #{human_size(limit)}.")
  end

  it "refuses a type the project route does not take, and sends nothing" do
    new_document_form
    expected = type_refusal("notes.docx")

    requests = with_file("notes.docx", 1.kilobyte) do |path|
      upload_requests do
        add_files_through_editor(path)
        expect(message_region).to have_text(expected, exact: true)
      end
    end

    expect(requests).to eq(0)
    expect(page).to have_no_css("lexxy-editor figure.attachment")
  end

  it "says every file refused in one batch, not only the last" do
    new_document_form
    limit = StoredFiles.config.image[:size]
    too_large = I18n.t("stored_files.editor.too_large_image", name: "IMG_3001.jpeg", size: human_size(limit + 1.megabyte),
                                                              limit: human_size(limit))
    wrong_type = type_refusal("notes.docx")

    with_file("IMG_3001.jpeg", limit + 1.megabyte) do |big|
      with_file("notes.docx", 1.kilobyte) do |doc|
        add_files_through_editor(big, doc)
        expect(message_region).to have_text(too_large)
        expect(message_region).to have_text(wrong_type)
        expect(message_region).to have_css("[data-slot='alert-description']", count: 2, visible: :all)
      end
    end
  end

  it "replaces the refusals of an earlier drop when the next drop is refused" do
    new_document_form
    first = type_refusal("first.docx")
    second = type_refusal("second.docx")

    with_file("first.docx", 1.kilobyte) do |one|
      with_file("second.docx", 1.kilobyte) do |two|
        add_files_through_editor(one)
        expect(message_region).to have_text(first)
        add_files_through_editor(two)
        expect(message_region).to have_text(second)
        expect(message_region).to have_no_text(first)
      end
    end
  end

  it "still replaces an earlier drop's refusals after the messages reconnect in the middle of that drop" do
    new_document_form
    page.execute_script(<<~JS)
      const messages = document.querySelector("[data-controller~='editor-messages']")
      messages.addEventListener("lexxy:file-accept", () => {
        messages.dataset.controller = ""
        queueMicrotask(() => { messages.dataset.controller = "editor-messages" })
      }, { once: true })
    JS
    first = type_refusal("first.docx")
    second = type_refusal("second.docx")

    with_file("first.docx", 1.kilobyte) do |one|
      with_file("second.docx", 1.kilobyte) do |two|
        add_files_through_editor(one)
        expect(message_region).to have_text(first)
        add_files_through_editor(two)
        expect(message_region).to have_text(second)
        expect(message_region).to have_no_text(first)
      end
    end
  end

  it "keeps a refusal showing after an allowed file in the same batch uploads" do
    new_document_form
    expected = type_refusal("notes.docx")

    with_file("notes.docx", 1.kilobyte) do |path|
      add_files_through_editor(path, Rails.root.join("spec/fixtures/files/avatar.png").to_s)
      expect_editor_value_to_hold_an_uploaded_file
      expect(message_region).to have_text(expected, exact: true)
    end
  end

  it "keeps its message region in the page from first render, and a showing message passes AAA in both themes" do
    new_document_form

    expect(message_region.text(:all)).to eq("")

    with_file("notes.docx", 1.kilobyte) do |path|
      add_files_through_editor(path)
      expect(message_region).to have_text(type_refusal("notes.docx"))
      expect_aaa_in_both_themes
    end
  end

  it "says an upload the server refused could not be added, and the next successful upload clears it" do
    new_document_form
    # The page's limit was rendered above; lowering the route's afterwards is how the server refuses what the editor let through.
    allow_any_instance_of(Workspaces::Projects::StoredFileUploadsController).to receive(:max_byte_size).and_return(1.kilobyte)
    expected = I18n.t("stored_files.editor.upload_failed", name: "IMG_2001.jpeg")

    with_file("IMG_2001.jpeg", 2.kilobytes) do |path|
      add_files_through_editor(path)
      expect(message_region).to have_text(expected, exact: true)
    end

    allow_any_instance_of(Workspaces::Projects::StoredFileUploadsController).to receive(:max_byte_size).and_call_original
    add_files_through_editor(Rails.root.join("spec/fixtures/files/avatar.png").to_s)

    expect(message_region).to have_no_css("[data-slot='alert-description']", visible: :all)
  end

  it "says the workspace has no room, rather than asking for a smaller file, when an upload doesn't fit" do
    new_document_form
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)
    expected = I18n.t("stored_files.editor.storage_full", name: "IMG_2001.jpeg")

    with_file("IMG_2001.jpeg", 2.kilobytes) do |path|
      add_files_through_editor(path)
      expect(message_region).to have_text(expected, exact: true)
    end
  end

  # The limit is lowered to 1 MB so the file refused is small; the 500 MB default is the route's spec's to prove.
  it "refuses a video over the video limit before it uploads, with the video message, once the app has video on" do
    switch_video_on
    new_document_form(file_limits: { "video" => { "size" => 1.megabyte } })
    expected = I18n.t("stored_files.editor.too_large_video", name: "walkthrough.mp4", size: human_size(2.megabytes), limit: human_size(1.megabyte))

    requests = with_file("walkthrough.mp4", 2.megabytes) do |path|
      upload_requests do
        add_files_through_editor(path)
        expect(message_region).to have_text(expected, exact: true)
      end
    end

    expect(requests).to eq(0)
    expect(page).to have_no_css("lexxy-editor figure.attachment")
  end

  it "takes a 25 MB video, which only the video limit holds, once the app has video on" do
    switch_video_on
    new_document_form
    path_requests = with_file("walkthrough.mp4", 25.megabytes) do |path|
      upload_requests do
        add_files_through_editor(path)
        expect(page).to have_css("lexxy-editor figure.attachment--file:not(:has(progress))", text: "walkthrough.mp4")
      end
    end

    expect(path_requests).to eq(1)
    expect(message_region.text(:all)).to eq("")
  end

  it "names a video among what it takes once the app has video on" do
    switch_video_on
    new_document_form(file_limits: { "pdf" => { "enabled" => false } })

    add_files_through_editor(Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s)

    expect(message_region).to have_text(type_refusal("sample.pdf", kinds: %w[image audio video]), exact: true)
  end
end
