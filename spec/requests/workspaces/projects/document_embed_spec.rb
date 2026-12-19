require "rails_helper"

RSpec.describe "An embed in a document, as its readers get it", type: :request do
  def document_with(embed_attributes = {})
    project = create(:project)
    resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
    embed = create(:embed, creator: project.created_by, workspace: project.workspace, **embed_attributes)
    resource.resourceable.write(%(<action-text-attachment sgid="#{embed.attachable_sgid}"></action-text-attachment>), by: project.created_by, workspace: project.workspace)
    [ embed.reload, resource, project ]
  end

  def read(resource, project)
    sign_in(project.created_by)
    get workspace_project_resource_path(project.workspace, project, resource)
    Nokogiri::HTML(response.body).at_css(".embed")
  end

  it "is a titled link to our own page, with nothing from the provider in the document" do
    embed, resource, project = document_with(title: "A <b>talk</b>")

    stand_in = read(resource, project)

    expect(stand_in.at_css("a.embed__open")["href"]).to start_with("/embeds/")
    expect(stand_in.text).to include(embed.title, I18n.t("embeds.open", provider: "YouTube"))
    expect(stand_in.css("b, iframe, script")).to be_empty
    expect(response.body).not_to match(%r{https://[\w.-]*(youtube|ytimg)})
  end

  it "draws its thumbnail from our own address once it is ready" do
    embed, resource, project = document_with
    embed.replace_thumbnail!(upload: file_fixture("stored_files/gps.jpg").open, uploader: nil).then { it.process(it.revision) }

    picture = read(resource, project).at_css("img")

    expect(picture["src"]).to start_with("/files/")
    expect(picture["alt"]).to eq("")
    get picture["src"]
    expect(response).to have_http_status(:ok)
  end

  it "keeps its title and offers no player once the provider no longer offers it" do
    embed, resource, project = document_with(title: "A talk")
    embed.lost!("unavailable")

    stand_in = read(resource, project)

    expect(stand_in.text).to include("A talk", I18n.t("embeds.unavailable", provider: "YouTube"))
    expect(stand_in.at_css("a")).to be_nil
  end

  it "says nothing about an embed the writer can't see when a save is refused and its form drawn again" do
    elsewhere, * = document_with(title: "A private talk")
    project = create(:project)
    sign_in(project.created_by)

    post workspace_project_resources_path(project.workspace, project),
         params: { resource: { title: "", type: "Document" }, document: { body: %(<p>Typed</p><action-text-attachment sgid="#{elsewhere.attachable_sgid}"></action-text-attachment>) } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(Nokogiri::HTML5(response.body).at_css("lexxy-editor")["value"]).to include("Typed")
    expect(response.body).not_to include("A private talk")
  end

  it "keeps the writer's own embed in the form when a save is refused" do
    project = create(:project)
    embed = create(:embed, creator: project.created_by, workspace: project.workspace, title: "My talk")
    sign_in(project.created_by)

    post workspace_project_resources_path(project.workspace, project),
         params: { resource: { title: "", type: "Document" }, document: { body: %(<action-text-attachment sgid="#{embed.attachable_sgid}"></action-text-attachment>) } }

    expect(Nokogiri::HTML5(response.body).at_css("lexxy-editor")["value"]).to include("My talk")
  end

  it "lets the page frame the providers' players and no other address" do
    get new_session_path

    frames = response.headers["Content-Security-Policy"][/frame-src ([^;]+)/, 1]
    expect(frames.split).to contain_exactly("https://www.youtube-nocookie.com", "https://player.vimeo.com", "https://w.soundcloud.com")
  end
end
