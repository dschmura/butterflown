require "rails_helper"

RSpec.describe "The top of a memory's page", type: :request, community_members: true, taking_part: true do
  def header = parsed_page.at_css("article header")

  def initials_in(node) = node.css("[data-initials]").map { it.text.strip }

  it "gives its author's initials, never their picture, and when it was added" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    author.update!(avatar_source: "gravatar", has_gravatar: true)
    memory = community_memory(community, author)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(initials_in(header)).to eq([ "AR" ])
    expect(header.css("img")).to be_empty
    expect(header.text.squish).to include("#{I18n.t('workspaces.memories.show.added')} #{header.at_css('time').text}")
    expect(header.at_css("a[href='#{edit_workspace_memory_path(community, memory)}']")).to be_nil
  end

  it "has no initials for someone anonymous, which would say who they are" do
    community = lakeside
    community.update!(anonymous_posting: true)
    memory = community_memory(community, person_in(community, "Ana", "Ruiz"), anonymous: true)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(initials_in(parsed_page)).to be_empty
  end

  it "gives its author the way to change it" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    sign_in(author)

    get workspace_memory_path(community, memory)

    expect(header.at_css("a[href='#{edit_workspace_memory_path(community, memory)}']").text.strip).to eq(I18n.t("workspaces.memories.show.change"))
  end

  it "puts initials beside each name under Who was there, but for one that was taken off" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    gone = person_in(community, "Cleo", "Park")
    memory = community_memory(community, author)
    words = memory.resources.sole
    words.mention(by: author, name: "Old Mr Hale")
    words.mention(by: author, person: gone).approve!
    community.memberships.find_by!(user: gone).leave!(remove_name: true)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(initials_in(parsed_page.at_css("[data-memory-who]"))).to eq(%w[AR OH])
  end

  it "puts initials beside each comment, but not beside an anonymous author's own" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, author, anonymous: true)
    [ author, person_in(community, "Ben", "Okafor") ].each { Comment.create!(commentable: memory, author: it, body: "I was there.") }
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(initials_in(parsed_page.at_css("[data-memory-comments]"))).to eq(%w[BO])
  end
end
