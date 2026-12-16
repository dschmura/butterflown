require "rails_helper"

RSpec.describe "Making an embed from a pasted link", type: :request do
  def paste(project, address) = post(workspace_project_embeds_path(project.workspace, project), params: { address: }, as: :json)

  it "answers what the editor puts in the link's place" do
    project = create(:project)
    sign_in(project.created_by)

    paste(project, "https://youtu.be/dQw4w9WgXcQ?si=tracking")

    embed = Embed.sole
    expect(embed).to have_attributes(creator: project.created_by, workspace: project.workspace, holder: nil)
    expect(response.parsed_body).to include("sgid" => embed.attachable_sgid, "content_type" => Embed::CONTENT_TYPE, "provider" => "YouTube")
    expect(response.parsed_body["html"]).to include("https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    expect(response.parsed_body["html"]).not_to include("tracking")
  end

  it "makes nothing of another address, or where the workspace turned embeds off" do
    project = create(:project)
    sign_in(project.created_by)

    paste(project, "https://example.com/watch?v=dQw4w9WgXcQ")
    expect(response).to have_http_status(:unprocessable_content)

    project.workspace.update!(file_limits: { "embed" => { "enabled" => false } })
    paste(project, "https://youtu.be/dQw4w9WgXcQ")
    expect(response).to have_http_status(:unprocessable_content)

    get new_workspace_project_resource_path(project.workspace, project)
    expect(response.body).not_to include('data-controller="embed-links"')
    expect(Embed.count).to eq(0)
  end

  it "makes nothing for someone outside the project, or past the budget of new files" do
    project = create(:project)
    sign_in(create(:user))
    paste(project, "https://youtu.be/dQw4w9WgXcQ")
    expect(Embed.count).to eq(0)

    sign_in(project.created_by)
    allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)
    paste(project, "https://youtu.be/dQw4w9WgXcQ")

    expect(response).to have_http_status(:too_many_requests)
    expect(Embed.count).to eq(0)
  end
end
