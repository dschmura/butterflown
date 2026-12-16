require "rails_helper"

RSpec.describe "An embed's own page", type: :request do
  def embed_in(project, **attributes)
    resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
    create(:embed, holder: resource.resourceable, workspace: project.workspace, **attributes)
  end

  it "holds a sandboxed player on the private address, which is told the site and never the page" do
    project = create(:project)
    embed = embed_in(project)
    sign_in(project.created_by)

    get embed_path(embed.signed_id(purpose: :embed))

    player = Nokogiri::HTML(response.body).at_css("iframe")
    expect(player["src"]).to eq("https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ")
    expect(player["title"]).to eq("A talk, on YouTube")
    expect(player["referrerpolicy"]).to eq("strict-origin")
    expect(player["allow"]).not_to include("autoplay")
    expect(player["sandbox"].split).to contain_exactly("allow-scripts", "allow-same-origin", "allow-presentation", "allow-popups")
  end

  it "tells no other provider where it is played" do
    expect(Embed::Provider::ALL.to_h { [ it.name, it.referrer_policy ] }).to eq("youtube" => "strict-origin", "vimeo" => "no-referrer", "soundcloud" => "no-referrer")
  end

  it "is not found for someone who can't see its document, or who isn't signed in" do
    embed = embed_in(create(:project))
    address = embed_path(embed.signed_id(purpose: :embed))

    get address
    expect(response).to redirect_to(new_session_path)

    sign_in(create(:user))
    get address
    expect(response).to have_http_status(:not_found)
    get embed_path("forged")
    expect(response).to have_http_status(:not_found)
  end

  it "is not found once the provider no longer offers it" do
    project = create(:project)
    embed = embed_in(project, state: "unavailable")
    sign_in(project.created_by)

    get embed_path(embed.signed_id(purpose: :embed))

    expect(response).to have_http_status(:not_found)
  end
end
