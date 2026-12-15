require "rails_helper"

# Images from before stored files: readers see no file name, and their markup carries no url or filename to find it by.
RSpec.describe "A document's figures from before stored files", type: :request do
  include StoredFileFixtures

  def signed_in_creator_with_photo(caption: nil)
    user = create(:user)
    workspace = create(:workspace)
    create(:membership, :owner, user: user, workspace: workspace)
    project = create(:project, workspace: workspace, created_by: user)
    resource = create(:resource, project: project, created_by: user, resourceable: create(:document))
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "family-at-home.jpg", content_type: "image/jpeg")
    attributes = { sgid: blob.attachable_sgid, url: "/rails/active_storage/blobs/redirect/x/family-at-home.jpg", filename: "family-at-home.jpg", caption: }
    resource.resourceable.update!(body: ActionText::Content.new(helpers.content_tag("action-text-attachment", "", attributes.compact)))
    sign_in(user)
    resource
  end

  def helpers = ActionController::Base.helpers

  def show_page(resource) = workspace_project_resource_path(resource.project.workspace, resource.project, resource)

  it "shows no file name under the image" do
    resource = signed_in_creator_with_photo

    get show_page(resource)

    figure = Nokogiri::HTML(response.body).at_css("figure.attachment")
    expect(figure.at_css("img")).to be_present
    expect(figure.text).not_to include("family-at-home")
    expect(figure.at_css("figcaption")).to be_nil
  end

  it "names the image file.jpg in the address readers fetch it from" do
    resource = signed_in_creator_with_photo

    get show_page(resource)

    source = Nokogiri::HTML(response.body).at_css("figure.attachment img")["src"]
    expect(source).not_to include("family-at-home")
    expect(URI(source).path).to end_with("/file.jpg")
  end

  it "labels a file that is not an image by its kind and size, never its name" do
    resource = signed_in_creator_with_photo
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4\n" + ("x" * 1.2.megabytes)), filename: "family-tax-return.pdf", content_type: "application/pdf")
    resource.resourceable.update!(body: ActionText::Content.new(helpers.content_tag("action-text-attachment", "", sgid: blob.attachable_sgid)))

    get show_page(resource)

    figure = Nokogiri::HTML(response.body).at_css("figure.attachment")
    expect(figure.text.squish).to eq(I18n.t("active_storage.blobs.blob.label", kind: I18n.t("active_storage.blobs.blob.kinds.pdf"), size: "1.2 MB"))
    expect(figure.text).not_to include("family-tax-return")
  end

  it "keeps the caption a writer gave the image" do
    resource = signed_in_creator_with_photo(caption: "Low tide")

    get show_page(resource)

    expect(Nokogiri::HTML(response.body).at_css("figure.attachment figcaption").text.strip).to eq("Low tide")
  end

  it "gives readers no url or filename attribute" do
    resource = signed_in_creator_with_photo

    get show_page(resource)

    expect(Nokogiri::HTML(response.body).css("[url], [filename]")).to be_empty
  end

  it "draws the image from a representation the stock route serves stripped" do
    resource = signed_in_creator_with_photo
    get show_page(resource)
    source = Nokogiri::HTML(response.body).at_css("figure.attachment img")["src"]

    get source

    expect(response).to have_http_status(:found)
  end

  it "still loads the image into the editor with its attributes" do
    resource = signed_in_creator_with_photo

    get edit_workspace_project_resource_path(resource.project.workspace, resource.project, resource)

    value = Nokogiri::HTML(response.body).at_css("lexxy-editor")["value"]
    attachment = Nokogiri::HTML.fragment(value).at_css("action-text-attachment")
    expect(attachment["sgid"]).to be_present
    expect(attachment["filename"]).to eq("family-at-home.jpg")
  end

  it "draws the editor's image from the stripping representation, not the refused raw blob" do
    resource = signed_in_creator_with_photo

    get edit_workspace_project_resource_path(resource.project.workspace, resource.project, resource)

    value = Nokogiri::HTML(response.body).at_css("lexxy-editor")["value"]
    url = Nokogiri::HTML.fragment(value).at_css("action-text-attachment")["url"]
    route = Rails.application.routes.recognize_path(url)
    expect(route).to include(controller: "active_storage/representations/redirect", filename: "file")
    expect(ActiveStorage::Variation.decode(route[:variation_key]).transformations).to include(saver: { strip: true })
  end

  it "only renders the editor's url: showing the edit page writes nothing to the body" do
    resource = signed_in_creator_with_photo

    get edit_workspace_project_resource_path(resource.project.workspace, resource.project, resource)

    stored = Nokogiri::HTML.fragment(resource.resourceable.reload.body.body.to_html).at_css("action-text-attachment")
    expect(stored["url"]).to eq("/rails/active_storage/blobs/redirect/x/family-at-home.jpg")
  end

  def editor_value(resource)
    get edit_workspace_project_resource_path(resource.project.workspace, resource.project, resource)
    Nokogiri::HTML(response.body).at_css("lexxy-editor")["value"]
  end

  def save_from_editor(resource, body)
    patch workspace_project_resource_path(resource.project.workspace, resource.project, resource),
      params: { resource: { title: resource.title, status: resource.status }, document: { body: } }
  end

  def stripping_route?(url)
    route = Rails.application.routes.recognize_path(url)
    route[:controller] == "active_storage/representations/redirect" && route[:filename] == "file" &&
      ActiveStorage::Variation.decode(route[:variation_key]).transformations[:saver] == { strip: true }
  end

  # Lexxy exports `url: this.src`, so a save from the editor stores the url the editor was given.
  it "stores the stripping representation's url once the editor saves the document" do
    resource = signed_in_creator_with_photo
    body = editor_value(resource)

    save_from_editor(resource, body)

    stored = Nokogiri::HTML.fragment(resource.resourceable.reload.body.body.to_html).at_css("action-text-attachment")
    expect(stripping_route?(stored["url"])).to be(true)
  end

  it "still shows readers a document saved from the editor stripped, with no url or filename" do
    resource = signed_in_creator_with_photo
    save_from_editor(resource, editor_value(resource))

    get show_page(resource)

    page = Nokogiri::HTML(response.body)
    expect(page.css("[url], [filename]")).to be_empty
    expect(stripping_route?(URI(page.at_css("figure.attachment img")["src"]).path)).to be(true)
  end
end
