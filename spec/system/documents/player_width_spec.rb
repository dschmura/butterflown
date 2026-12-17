require "rails_helper"

# A player that takes its width from its wrapper is drawn 0 px wide when the wrapper takes its width from the player.
RSpec.describe "The width of a player in a saved document", type: :system do
  def open_document_with(kind, **attributes)
    project = create(:project)
    recording = create(:stored_file, kind:, uploader: project.created_by, workspace: project.workspace)
    resource = create(:resource, project:, resourceable: create(:document))
    resource.resourceable.write(%(<action-text-attachment sgid="#{recording.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    recording.reload.update!(state: "ready", details: { "duration" => 3 }, **attributes)
    yield recording if block_given?
    sign_in_via_cookie(project.created_by)
    visit workspace_project_resource_path(project.workspace, project, resource)
  end

  def width_of(selector) = page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().width")

  it "is the figure's for a recording" do
    open_document_with("audio")

    expect(page).to have_css("figure audio")
    expect(width_of("figure audio")).to be > width_of("figure") * 0.9
  end

  it "is what a shown cover leaves for a recording with one" do
    open_document_with("audio") do |recording|
      cover = recording.children.create!(kind: "image", slot: "cover", state: "ready", width: 320, height: 320, edits: { "shown" => true }, uploader: recording.uploader, workspace: recording.workspace)
      cover.file.attach(io: file_fixture("stored_files/gps.jpg").open, filename: "file.jpg", content_type: "image/jpeg")
    end

    expect(page).to have_css("figure img + audio")
    expect(width_of("figure audio")).to be > width_of("figure") * 0.6
  end

  it "is the figure's for a video" do
    open_document_with("video", width: 1280, height: 720)

    expect(page).to have_css("figure video")
    expect(width_of("figure video")).to be > width_of("figure") * 0.9
  end
end
