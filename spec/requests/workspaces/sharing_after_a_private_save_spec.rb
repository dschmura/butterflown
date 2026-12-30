require "rails_helper"

RSpec.describe "Sharing after a private save", type: :request, community_members: true, taking_part: true do
  def share_link = parsed_page.at_css("a[href*='share=true']")

  it "is offered on a memory only its author can see" do
    community = lakeside
    author = member_in(community)
    memory = private_memory(community, author)
    sign_in(author)

    get workspace_memory_path(community, memory)

    expect(share_link["href"]).to eq(edit_workspace_memory_path(community, memory, share: true))
  end

  it "isn't offered on a shared memory, to its author or anyone else" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    [ author, member_in(community) ].each do |viewer|
      sign_in(viewer)
      get workspace_memory_path(community, memory)

      expect(response).to have_http_status(:ok)
      expect(share_link).to be_nil
    end
  end

  it "isn't offered while the community takes no changes" do
    community = lakeside
    author = member_in(community)
    memory = private_memory(community, author)
    community.update!(archived_at: Time.current)
    sign_in(author)

    get workspace_memory_path(community, memory)

    expect(response).to have_http_status(:ok)
    expect(share_link).to be_nil
  end

  it "isn't offered while moderation holds the memory" do
    community = lakeside
    author = member_in(community)
    memory = private_memory(community, author)
    memory.own_parts.sole.update_columns(hidden_at: Time.current)
    sign_in(author)

    get workspace_memory_path(community, memory)

    expect(response).to have_http_status(:ok)
    expect(share_link).to be_nil
  end

  it "opens the audience only when asked to" do
    community = lakeside
    author = member_in(community)
    memory = private_memory(community, author)
    sign_in(author)

    open = [ { share: true }, {} ].map do |params|
      get edit_workspace_memory_path(community, memory, **params)
      parsed_page.at_css("[data-controller=modal]:has(> #memory-audience)")["data-modal-open-value"]
    end

    expect(open).to eq(%w[true false])
  end
end
