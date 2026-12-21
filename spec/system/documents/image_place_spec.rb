require "rails_helper"

RSpec.describe "An image in a document", type: :system do
  include StoredFileFixtures

  def tall_photo = Vips::Image.black(600, 900).jpegsave_buffer

  def visit_document_with_a_tall_photo
    project = create(:project)
    resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
    stored_file = create(:stored_file, uploader: project.created_by, workspace: project.workspace, description: "A lighthouse").seal_upload!(StringIO.new(tall_photo))
    resource.resourceable.write(%(<action-text-attachment sgid="#{stored_file.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    stored_file.reload.process(stored_file.revision)
    sign_in_via_cookie(project.created_by)
    visit workspace_project_resource_path(project.workspace, project, resource)
  end

  def image_box = page.evaluate_script(<<~JS)
    (() => {
      const img = document.querySelector("figure.attachment img")
      const box = img.getBoundingClientRect()
      return { loaded: img.complete && img.naturalWidth > 0, width: Math.round(box.width), height: Math.round(box.height), ratio: img.naturalWidth / img.naturalHeight }
    })()
  JS

  it "takes its place before it loads, the size it is once loaded, so the words below it never move" do
    holding = true
    held = []
    cdp_intercept(%r{/files/}) { |request| holding ? held << request : request.continue }

    visit_document_with_a_tall_photo
    expect(page).to have_css("figure.attachment img[alt='A lighthouse']")
    loading = image_box
    holding = false
    held.each(&:continue)
    loaded = page.document.synchronize { image_box.tap { raise Capybara::ExpectationNotMet, "the image hasn't loaded yet" unless it["loaded"] } }

    expect(loading["loaded"]).to be(false)
    expect(loading["width"]).to eq(loaded["width"])
    expect(loading["height"]).to be_within(1).of(loaded["height"]) # whole-pixel attributes round the shape
    expect(loaded["width"].to_f / loaded["height"]).to be_within(0.01).of(loaded["ratio"])
  end
end
