# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A saved document's PDF card", type: :system do
  include QpdfHelpers

  # The test adapter only records broadcasts, so these examples deliver them as production does.
  around do |example|
    ActionCable.server.config.cable = { "adapter" => "async" }
    ActionCable.server.restart
    example.run
  ensure
    ActionCable.server.config.cable = { "adapter" => "test" }
    ActionCable.server.restart
  end

  def reading_a_document_with_a_processing_pdf
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace:, created_by: user)
    resource = create(:resource, project:, created_by: user)
    stored_file = create(:stored_file, kind: "pdf", uploader: user, workspace:, holder: resource.resourceable)
    stored_file.upload.attach(io: StringIO.new(sample_pdf), filename: "upload", content_type: "application/pdf")
    revision = stored_file.begin_processing!
    node = ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: stored_file.attachable_sgid, "content-type": "application/pdf", caption: "Minutes of the meeting")
    resource.resourceable.update!(body: ActionText::Content.new(node))
    sign_in_via_cookie(user)
    visit workspace_project_resource_path(workspace, project, resource)
    expect(page).to have_text(I18n.t("stored_files.stored_file.preparing_pdf"))
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
    [ stored_file, revision ]
  end

  it "swaps the preparing line for the card's link when processing finishes, and passes AAA in both themes" do
    stored_file, revision = reading_a_document_with_a_processing_pdf

    stored_file.process(revision)

    expect(page).to have_no_text(I18n.t("stored_files.stored_file.preparing_pdf"))
    name = "#{I18n.t("stored_files.stored_file.download_pdf")}#{I18n.t("stored_files.stored_file.download_pdf_caption", caption: "Minutes of the meeting")}"
    expect(page).to have_link(name, exact: true, href: stored_file_path(stored_file.signed_id(purpose: :stored_file)))
    expect(page).to have_css("figure figcaption", text: "Minutes of the meeting")
    details = "#{I18n.t("stored_files.stored_file.details_link")}#{I18n.t("stored_files.stored_file.details_link_name", name: "Minutes of the meeting")}"
    expect(page).to have_link(details, exact: true, href: stored_file_details_path(stored_file.signed_id(purpose: :stored_file)))
    expect_aaa_in_both_themes
  end
end
