require "rails_helper"

# A reader opens the transcript folded under a recording, with the keyboard alone.
RSpec.describe "A recording's transcript under its player", type: :system do
  it "is folded until it is opened from the keyboard, is at least 44 px tall to press, and passes AAA in both themes" do
    project = create(:project)
    recording = create(:stored_file, kind: "audio", uploader: project.created_by, workspace: project.workspace)
    resource = create(:resource, project:, resourceable: create(:document))
    resource.resourceable.write(%(<action-text-attachment sgid="#{recording.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    recording.reload.update!(state: "ready", details: { "duration" => 3 })
    recording.write_transcript!("<p><strong>Ana:</strong> Hello there.</p>", by: project.created_by)
    sign_in_via_cookie(project.created_by)
    visit workspace_project_resource_path(project.workspace, project, resource)
    expect(page).to have_css("figure summary", text: I18n.t("stored_files.stored_file.transcript"))
    expect(page).to have_no_text("Hello there.")

    page.execute_script("document.querySelector('figure summary').focus()")
    page.driver.browser.keyboard.type(:enter)

    expect(page).to have_text("Ana: Hello there.")
    expect(page.evaluate_script("document.querySelector('figure summary').getBoundingClientRect().height")).to be >= 44
    expect_aaa_in_both_themes
  end
end
