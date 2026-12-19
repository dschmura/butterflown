require "rails_helper"

RSpec.describe "An animated image in a document, as its readers get it", type: :request do
  include StoredFileFixtures

  def resource_with(fixture, **attributes)
    project = create(:project)
    resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
    stored_file = create(:stored_file, uploader: project.created_by, workspace: project.workspace, **attributes).seal_upload!(StringIO.new(fixture_bytes(fixture)))
    resource.resourceable.write(%(<action-text-attachment sgid="#{stored_file.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    stored_file.reload.process(stored_file.revision)
    sign_in(project.created_by)
    [ resource, stored_file.reload ]
  end

  it "draws the still, with a link that plays the animation and nothing that plays by itself" do
    resource, stored_file = resource_with("two_frames.gif", description: "A cat waves")

    figure = page_of(resource).at_css("figure.attachment")

    expect(figure.at_css("a.animation__play").text.squish).to eq("Play the animation: A cat waves")
    expect(figure.css("img").flat_map { [ it["src"], it["srcset"] ] }.join).not_to include("animation")
    get figure.at_css("img")["src"]
    expect(response.media_type).to eq(stored_file.file.content_type)
  end

  it "serves the animation from that link, sandboxed and never cached by others" do
    resource, stored_file = resource_with("two_frames.gif")
    address = page_of(resource).at_css("a.animation__play")["href"]

    get address

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("image/webp")
    expect(response.body.b).to eq(stored_file.animation.download.b)
    expect(response.headers["Content-Security-Policy"]).to eq(StoredFilesController::SANDBOX_POLICY)
    expect(response.headers["Cache-Control"]).to include("private", "no-store")
  end

  it "is not found for someone who can't see the document" do
    _resource, stored_file = resource_with("two_frames.gif")
    sign_in(create(:user))

    get served_path(stored_file, animation: true)

    expect(response).to have_http_status(:not_found)
  end

  it "offers nothing to play for a still, whose animation is not found" do
    resource, stored_file = resource_with("gps.jpg")

    expect(page_of(resource).at_css("figure.attachment a.animation__play")).to be_nil
    get served_path(stored_file, animation: true)
    expect(response).to have_http_status(:not_found)
  end

  it "tells the owner when the animation was left out" do
    allow(StoredFile::AnimationCleaning).to receive(:clean).and_raise(StoredFile::Cleaning::Refused, :too_many_pixels)
    _resource, stored_file = resource_with("two_frames.gif")

    get stored_file_details_path(stored_file.signed_id(purpose: :stored_file))

    expect(response.body).to include(I18n.t("stored_files.details.show.animation_left_out"))
  end
end
