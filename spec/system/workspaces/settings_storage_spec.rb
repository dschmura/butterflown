require "rails_helper"

RSpec.describe "Storage on the workspace's limits page", type: :system do
  def visit_limits_using(bytes, of: 10.gigabytes)
    workspace = create(:workspace)
    owner = add_member(workspace, role: :owner).user
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("kept"), filename: "stored", content_type: "application/octet-stream", identify: false)
    ActiveStorage::Attachment.insert!({ record_type: "StoredFile", record_id: create(:stored_file, workspace:).id, name: "file", blob_id: blob.id, created_at: Time.current })
    blob.update_columns(byte_size: bytes)
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(of)
    sign_in_via_form(owner)
    visit edit_workspace_settings_path(workspace)
  end

  it "says how much is used of how much, and how to free some" do
    visit_limits_using(2.gigabytes)

    expect(page).to have_css("[role=meter][aria-valuetext='2 GB of 10 GB used']")
    expect(page).to have_text(I18n.t("workspaces.settings.edit.storage.description"))
    expect(page).to have_text(I18n.t("workspaces.settings.edit.storage.deleted_frees", count: 30))
    expect(page).to have_no_text("nearly full")
  end

  it "says deleting frees nothing in an app that keeps deleted things forever" do
    allow(DeletedRetention).to receive(:days).and_return(nil)

    visit_limits_using(2.gigabytes)

    expect(page).to have_text(I18n.t("workspaces.settings.edit.storage.deleted_kept"))
  end

  it "says in words that storage is nearly full" do
    visit_limits_using(8.gigabytes)

    expect(page).to have_text("Storage is nearly full.")
    expect_aaa_in_both_themes(include: [ "#settings-storage" ])
  end

  it "says in words that storage is full" do
    visit_limits_using(11.gigabytes)

    expect(page).to have_text("Storage is full, so new files can't be added.")
    expect(page).to have_css("[role=meter][aria-valuetext='11 GB of 10 GB used']")
    expect_aaa_in_both_themes(include: [ "#settings-storage" ])
  end

  it "says only what is used when there is no limit" do
    visit_limits_using(2.gigabytes, of: nil)

    expect(page).to have_text("2 GB used")
    expect(page).to have_no_css("[role=meter]")
  end
end
