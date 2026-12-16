require "rails_helper"

# What a reader's page keeps of a recording's transcript; see /docs/developer/stored-files.
RSpec.describe "A recording's transcript in a document", type: :request do
  include StoredFileFixtures

  def recording_in_a_document(kind, transcript: nil, state: "ready")
    project = create(:project)
    sign_in(project.created_by)
    recording = create(:stored_file, kind:, uploader: project.created_by, workspace: project.workspace)
    resource = create(:resource, project:, resourceable: create(:document))
    resource.resourceable.write(%(<action-text-attachment sgid="#{recording.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    recording.reload.update!(state:, details: { "duration" => 2 }, width: 64, height: 36)
    recording.write_transcript!(transcript, by: project.created_by) if transcript
    page_of(resource).at_css("figure.attachment")
  end

  %w[audio video].each do |kind|
    it "folds it under an #{kind} player, after the player, with its formatting" do
      figure = recording_in_a_document(kind, transcript: "<p><strong>Ana:</strong> Hello there.</p>")

      disclosure = figure.at_css("#{kind} ~ details, div:has(> #{kind}) ~ details")
      expect(disclosure.at_css("summary").text.strip).to eq(I18n.t("stored_files.stored_file.transcript"))
      expect(disclosure.at_css("p").inner_html).to eq("<strong>Ana:</strong> Hello there.")
      expect(disclosure["open"]).to be_nil
    end
  end

  it "draws none for a recording without one, or one still being prepared" do
    expect(recording_in_a_document("audio").at_css("details")).to be_nil
    expect(recording_in_a_document("audio", transcript: "<p>Words</p>", state: "processing").at_css("details")).to be_nil
  end

  it "drops a script or a handler written into it" do
    figure = recording_in_a_document("audio", transcript: '<p onclick="steal()">Words</p><script>steal()</script>')

    expect(figure.at_css("details p").attributes).to be_empty
    expect(figure.at_css("script")).to be_nil
  end
end
