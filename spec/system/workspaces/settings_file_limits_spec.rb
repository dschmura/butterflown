require "rails_helper"

RSpec.describe "Workspace file limits", type: :system do
  def megabytes_over_the_pdf_ceiling = (StoredFiles.config.pdf[:size] / 1.megabyte + 1).to_s

  def pdf_ceiling_refusal
    I18n.t("stored_files.limits.errors.above_ceiling", file_type: "PDFs",
                                                       max: ActiveSupport::NumberHelper.number_to_human_size(StoredFiles.config.pdf[:size]))
  end

  it "lets an admin lower the PDF size and turn SVG off, and shows both saved" do
    workspace = create(:workspace, name: "Acme")
    sign_in_new_owner_of(workspace)
    visit edit_workspace_settings_path(workspace)

    fill_in "Largest PDF (MB)", with: "2"
    uncheck "Accept SVG images"
    click_button "Save file limits"

    expect(page).to have_text(I18n.t("workspaces.settings.update.success"))
    expect(page).to have_field("Largest PDF (MB)", with: "2")
    expect(page).to have_unchecked_field("Accept SVG images")
    expect(workspace.reload.file_limits).to eq({ "pdf" => { "size" => 2.megabytes }, "svg" => { "enabled" => false } })
  end

  it "groups each file type's settings under its name" do
    workspace = create(:workspace, name: "Acme")
    sign_in_new_owner_of(workspace)
    visit edit_workspace_settings_path(workspace)

    within_fieldset("PDFs") do
      expect(page).to have_css("legend[data-slot='legend']")
      expect(page).to have_checked_field("Accept PDFs")
      expect(page).to have_field("Largest PDF (MB)")
      expect(page).to have_no_field("Largest image (MB)")
    end
  end

  it "names the refusal beside the section and keeps what was typed" do
    workspace = create(:workspace, name: "Acme")
    sign_in_new_owner_of(workspace)
    visit edit_workspace_settings_path(workspace)

    fill_in "Largest PDF (MB)", with: megabytes_over_the_pdf_ceiling
    click_button "Save file limits"

    expect(page).to have_link(pdf_ceiling_refusal, href: "#file_limits_pdf_size_mb")
    expect(page).to have_css("input#file_limits_pdf_size_mb[aria-invalid='true']")
    expect(find("input#file_limits_pdf_size_mb")["aria-describedby"]).to start_with("file_limits_pdf_size_mb-error")
    expect(page).to have_field("Largest PDF (MB)", with: megabytes_over_the_pdf_ceiling)
    expect(page).to have_css("[data-slot='error-summary']", focused: true)
  end

  it "passes axe on the settings page with the form filled and refused, in both themes" do
    workspace = create(:workspace, name: "Acme", file_limits: { "pdf" => { "size" => 2.megabytes }, "svg" => { "enabled" => false } })
    sign_in_new_owner_of(workspace)
    visit edit_workspace_settings_path(workspace)
    expect(page).to have_text("File limits")
    expect_aaa_in_both_themes(axe_options)

    fill_in "Largest PDF (MB)", with: megabytes_over_the_pdf_ceiling
    click_button "Save file limits"
    expect(page).to have_text(pdf_ceiling_refusal)
    expect_aaa_in_both_themes(axe_options)
  end
end
