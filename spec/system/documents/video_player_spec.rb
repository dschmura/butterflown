# frozen_string_literal: true

require "rails_helper"

# A document holding a video in each state a reader can meet; see /docs/developer/stored-files.
RSpec.describe "Videos in a saved document", type: :system do
  include StoredFileFixtures

  def video_node(video, caption: nil)
    %(<action-text-attachment sgid="#{video.attachable_sgid}"#{%( caption="#{caption}") if caption}></action-text-attachment>)
  end

  def document_with_three_videos
    project = create(:project)
    user = project.created_by
    resource = create(:resource, project:, title: "Site walk", resourceable: create(:document))
    ready, failed = 2.times.map { create(:stored_file, kind: "video", uploader: user, workspace: project.workspace) }
    resource.resourceable.write([ video_node(ready, caption: "Ready clip"), video_node(failed) ].join, by: user, workspace: project.workspace)
    ready.reload.update!(state: "ready", details: { "duration" => 42 }, width: 64, height: 36)
    failed.reload.update!(state: "failed", failure: "not_cleaned")
    # Only two videos may wait at once, so the third is made once the others are done.
    preparing = create(:stored_file, kind: "video", uploader: user, workspace: project.workspace)
    resource.resourceable.write([ video_node(ready, caption: "Ready clip"), video_node(preparing), video_node(failed) ].join, by: user, workspace: project.workspace)
    ready_stored_file(parent: ready, workspace: project.workspace, uploader: user, slot: "poster")
    create(:stored_file, parent: ready, workspace: project.workspace, uploader: user, kind: "caption", state: "ready", label: "English", edits: { "shown" => true })
    [ user, resource, preparing ]
  end

  it "draws a ready video as a still player with its caption track beside a preparing and a failed one, and passes AAA in both themes" do
    user, resource, = document_with_three_videos
    sign_in_via_form(user)

    visit workspace_project_resource_path(resource.project.workspace, resource.project, resource)

    expect(page).to have_css("figure video[controls][preload='none'][playsinline][poster]", count: 1)
    expect(page).to have_text(I18n.t("stored_files.stored_file.video", duration: "0:42"))
    expect(page).to have_text(I18n.t("stored_files.stored_file.preparing_video"))
    expect(page).to have_text(I18n.t("stored_files.stored_file.failed_video"))
    expect(page).to have_css("figure video track[kind='captions'][label='English']", visible: :all, count: 1)
    expect(page.evaluate_script("document.querySelector('figure video').paused")).to be(true)
    # Audits the player's markup, track included; axe says nothing of whether a video needs captions or has good ones.
    expect_aaa_in_both_themes
  end
end
