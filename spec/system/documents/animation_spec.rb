require "rails_helper"

RSpec.describe "An animated image in a document", type: :system do
  include StoredFileFixtures

  def visit_document_with_an_animation
    project = create(:project)
    resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
    stored_file = create(:stored_file, uploader: project.created_by, workspace: project.workspace, description: "A cat waves").seal_upload!(StringIO.new(fixture_bytes("two_frames.gif")))
    resource.resourceable.write(%(<action-text-attachment sgid="#{stored_file.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    stored_file.reload.process(stored_file.revision)
    sign_in_via_cookie(project.created_by)
    visit workspace_project_resource_path(project.workspace, project, resource)
  end

  def shown = page.evaluate_script("document.querySelector('figure.attachment img').currentSrc")

  # An image still loading measures 0 wide, so wait for the one showing to load.
  def width_shown
    page.document.synchronize do
      page.evaluate_script("(() => { const img = document.querySelector('figure.attachment img'); return img.complete && img.naturalWidth > 0 ? img.getBoundingClientRect().width : null })()") ||
        raise(Capybara::ExpectationNotMet, "the image hasn't loaded yet")
    end
  end

  def control = page.evaluate_script("(() => { const box = document.querySelector('.animation__play').getBoundingClientRect(); return [ box.top, box.height, box.width ].map(Math.round) })()")

  def focused = page.evaluate_script("document.activeElement.textContent.trim()")

  it "plays in place when asked, and goes back to its still when stopped" do
    visit_document_with_an_animation
    expect(page).to have_css("a.animation__play", text: "Play the animation")
    expect(shown).not_to include("animation")
    width = width_shown
    top, height, control_width = control
    expect(control_width).to be < 250
    expect_aaa_in_both_themes

    find("a.animation__play").click

    expect(page).to have_no_css("a.animation__play")
    expect(page).to have_button("Stop the animation: A cat waves")
    expect(page).to have_css("figure.attachment img[src*='animation']")
    expect(focused).to eq("Stop the animation: A cat waves")
    expect(width_shown).to eq(width)
    expect(control.first(2)).to eq([ top, height ])
    expect_aaa_in_both_themes

    find("button.animation__play").send_keys(:enter)

    expect(page).to have_no_button("Stop the animation: A cat waves")
    expect(page).to have_css("figure.attachment img[srcset]:not([src*='animation'])")
    expect(focused).to eq("Play the animation: A cat waves")
  end

  it "goes back to the still when the animation can't be loaded" do
    visit_document_with_an_animation
    page.execute_script("document.querySelector('a.animation__play').href = '/files/gone?animation=true'")

    find("a.animation__play").click

    expect(page).to have_css("a.animation__play")
    expect(page).to have_css("figure.attachment img[srcset]:not([src*='animation'])")
  end

  it "keeps playing through a page refresh" do
    visit_document_with_an_animation
    find("a.animation__play").click
    expect(page).to have_button("Stop the animation: A cat waves")

    page.execute_script("document.querySelector('button.animation__play').dataset.kept = 'yes'; document.addEventListener('turbo:morph', () => document.body.dataset.morphed = 'yes', { once: true })")

    page.execute_script("Turbo.session.refresh(document.baseURI)")

    expect(page).to have_css("body[data-morphed='yes']")
    expect(page).to have_css("button.animation__play[data-kept='yes']")
    expect(page).to have_css("figure.attachment img[src*='animation']")
  end

  it "is still again on a page kept for the back button" do
    visit_document_with_an_animation
    find("a.animation__play").click
    expect(page).to have_button("Stop the animation: A cat waves")

    page.execute_script("document.dispatchEvent(new CustomEvent('turbo:before-cache'))")

    expect(page).to have_no_button("Stop the animation: A cat waves")
    expect(page).to have_css("a.animation__play")
  end
end
