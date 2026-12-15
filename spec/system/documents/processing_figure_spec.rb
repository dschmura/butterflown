# frozen_string_literal: true

require "rails_helper"

# Both reader pages, member and client, subscribe to the document's stream, and processing refreshes it; see /docs/developer/stored-files.
RSpec.describe "A saved document's processing figure", type: :system do
  include StoredFileFixtures

  # The test adapter only records broadcasts, so these examples deliver them as production does.
  around do |example|
    ActionCable.server.config.cable = { "adapter" => "async" }
    ActionCable.server.restart
    example.run
  ensure
    ActionCable.server.config.cable = { "adapter" => "test" }
    ActionCable.server.restart
  end

  # A saved document whose image the job has claimed but not finished, open on its reader page.
  def reading_a_document_with_a_processing_image(paragraphs_before: 0)
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace:, created_by: user)
    resource = create(:resource, project:, created_by: user)
    stored_file = create(:stored_file, uploader: user, workspace:, holder: resource.resourceable)
    stored_file.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")
    revision = stored_file.begin_processing!
    node = ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: stored_file.attachable_sgid, "content-type": "image/jpeg", alt: "A bar chart")
    resource.resourceable.update!(body: ActionText::Content.new(filler_paragraphs(paragraphs_before) + node))
    sign_in_via_cookie(user)
    visit workspace_project_resource_path(workspace, project, resource)
    expect(page).to have_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
    page.execute_script("window.readerPageNotReloaded = true")
    [ stored_file, revision ]
  end

  # The same, shared with a client and open on the client area's reader page.
  def a_client_reading_a_document_with_a_processing_image(paragraphs_before: 0)
    member = create(:user)
    project = create(:project, workspace: member.workspaces.sole, created_by: member, clientside_enabled: true)
    resource = create(:resource, project:, created_by: member, status: "published", shared_with_client: true)
    stored_file = create(:stored_file, uploader: member, workspace: project.workspace, holder: resource.resourceable)
    stored_file.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")
    revision = stored_file.begin_processing!
    node = ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: stored_file.attachable_sgid, "content-type": "image/jpeg", alt: "A bar chart")
    resource.resourceable.update!(body: ActionText::Content.new(filler_paragraphs(paragraphs_before) + node))
    client = create(:client_access, project:).user
    sign_in_via_cookie(client)
    visit clientside_project_resource_path(project, resource)
    expect(page).to have_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
    page.execute_script("window.readerPageNotReloaded = true")
    [ stored_file, revision ]
  end

  def not_reloaded? = page.evaluate_script("window.readerPageNotReloaded") == true

  def filler_paragraphs(count)
    ActionController::Base.helpers.safe_join(Array.new(count) { |n| ActionController::Base.helpers.content_tag("p", "Paragraph #{n + 1} of the reading.") })
  end

  def scroll_reader_to(y)
    page.execute_script("window.scrollTo(0, #{y})")
    expect(page.evaluate_script("window.scrollY")).to be_within(2).of(y)
  end

  def reader_scroll_position = page.evaluate_script("window.scrollY")

  it "swaps the preparing line for the image when processing finishes, without a reload, and passes AAA in both themes" do
    stored_file, revision = reading_a_document_with_a_processing_image

    stored_file.process(revision)

    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_css("figure img[alt='A bar chart']")
    expect(not_reloaded?).to be(true)
    expect_aaa_in_both_themes
  end

  it "swaps the preparing line for the failure line when processing fails, without a reload" do
    stored_file, revision = reading_a_document_with_a_processing_image

    stored_file.fail_stuck!(revision)

    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_text(I18n.t("stored_files.stored_file.failed"))
    expect(not_reloaded?).to be(true)
  end

  it "swaps the preparing line for the image on a client's reader page, without a reload, and passes AAA in both themes" do
    stored_file, revision = a_client_reading_a_document_with_a_processing_image

    stored_file.process(revision)

    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_css("figure img[alt='A bar chart']")
    expect(not_reloaded?).to be(true)
    expect_aaa_in_both_themes
  end

  it "keeps the reader's place on the document page when the figure becomes the image" do
    stored_file, revision = reading_a_document_with_a_processing_image(paragraphs_before: 80)
    scroll_reader_to(1200)

    stored_file.process(revision)

    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_css("figure img[alt='A bar chart']")
    expect(reader_scroll_position).to be_within(4).of(1200)
  end

  it "keeps a client's place on their reader page when the figure becomes the image" do
    stored_file, revision = a_client_reading_a_document_with_a_processing_image(paragraphs_before: 80)
    scroll_reader_to(1200)

    stored_file.process(revision)

    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing"))
    expect(page).to have_css("figure img[alt='A bar chart']")
    expect(reader_scroll_position).to be_within(4).of(1200)
  end
end
