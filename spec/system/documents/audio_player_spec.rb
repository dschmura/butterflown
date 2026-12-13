# frozen_string_literal: true

require "rails_helper"

# A recording added in the editor, cleaned through the real ffmpeg, and read back; see /docs/developer/stored-files.
RSpec.describe "A recording in a saved document", type: :system,
               skip: (%w[ffmpeg ffprobe exiftool].all? { |tool| ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } } ? false : "ffmpeg, ffprobe and exiftool must be on the PATH") do
  before(:context) do
    @made_recordings = Dir.mktmpdir("recordings")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/audio/make.sh").to_s, @made_recordings, out: File::NULL, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@made_recordings) }

  def saved_document_with_a_recording
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace:, created_by: user)
    sign_in_via_form(user)
    visit new_workspace_project_resource_path(workspace, project)
    fill_in I18n.t("workspaces.projects.resources.new.title_label"), with: "Standup notes"
    find("lexxy-editor button[name='file']").click
    find("lexxy-editor input[type='file']", visible: :all).set(File.join(@made_recordings, "tagged.mp3"))
    expect(page).to have_css("lexxy-editor figure.attachment--file .attachment__name", text: "upload", exact_text: true)
    click_button I18n.t("workspaces.projects.resources.new.submit")
    expect(page).to have_no_css("lexxy-editor")
    perform_enqueued_jobs(only: StoredFile::ProcessJob)
    visit workspace_project_resource_path(workspace, project, Resource.find_by!(title: "Standup notes"))
  end

  it "shows one player that never plays by itself, named with the recording's length, and passes AAA in both themes" do
    saved_document_with_a_recording

    expect(page).to have_css("figure audio[controls][preload='none']", count: 1)
    expect(page).to have_no_css("audio[autoplay], audio[loop]")
    name = I18n.t("stored_files.stored_file.audio", duration: "0:03")
    expect(page.find("figure audio")["title"]).to eq(name)
    expect(page).to have_css("figure p.attachment__label", text: name, exact_text: true)
    expect(page.evaluate_script("document.querySelector('figure audio').paused")).to be(true)
    expect(page.html).not_to include("tagged.mp3")
    expect_aaa_in_both_themes
  end
end
