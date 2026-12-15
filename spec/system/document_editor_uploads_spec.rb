# frozen_string_literal: true

require "rails_helper"

# Lexxy draws a new image from the blobUrlTemplate; see /docs/developer/stored-files.
RSpec.describe "Uploading into the document editor", type: :system do
  it "draws an attached image from the uploader-only preview, with no upload error" do
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace: workspace, created_by: user)
    sign_in_via_cookie(user)

    visit new_workspace_project_resource_path(workspace, project)
    attach_through_editor("details.jpg", "image/jpeg")

    expect(page).to have_css("lexxy-editor figure img[src^='/files/'][src$='/preview']")
    expect(page).to have_no_text("Error uploading")
  end

  it "shows an attached PDF as a file figure, with no upload error" do
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace: workspace, created_by: user)
    sign_in_via_cookie(user)

    visit new_workspace_project_resource_path(workspace, project)
    attach_through_editor("sample.pdf", "application/pdf")

    expect(page).to have_css("lexxy-editor figure.attachment--file .attachment__name", exact_text: "upload")
    expect(StoredFile.where(uploader: user, workspace: workspace, kind: "pdf")).to exist
    expect(page).to have_no_text("Error uploading")
  end

  # Setting the toolbar's file input to an accepted file freezes the page's scripts under Cuprite; this calls what its onchange calls.
  def attach_through_editor(name, type)
    bytes = Base64.strict_encode64(file_fixture("stored_files/#{name}").binread)
    cdp_execute(<<~JS)
      const data = Uint8Array.from(atob("#{bytes}"), (c) => c.charCodeAt(0));
      const file = new File([data], "#{name}", { type: "#{type}" });
      document.querySelector("lexxy-editor").contents.uploadFiles([ file ], { selectLast: true });
    JS
  end
end
