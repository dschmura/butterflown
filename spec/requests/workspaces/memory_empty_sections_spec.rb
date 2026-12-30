require "rails_helper"

RSpec.describe "Being asked what you remember, on a memory's page", type: :request, community_members: true, taking_part: true do
  def invitation = parsed_page.at_css("[data-remember-too]")

  def ways_to_add(community, memory) = parsed_page.css("a[href='#{new_workspace_memory_reflection_path(community, memory)}']")

  it "asks once, after the story, and leaves out the section with nothing in it" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(invitation.text).to include(I18n.t("workspaces.memories.show.remember_too"))
    expect(ways_to_add(community, memory).size).to eq(1)
    expect(parsed_page.text).not_to include(I18n.t("workspaces.memories.show.reflections"))
    expect(parsed_page.at_css("[data-memory-comments] p").text.strip).to eq(I18n.t("workspaces.memories.show.no_comments"))
  end

  it "doesn't ask someone who has added theirs, and shows it with the others'" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    writer = member_in(community)
    memory.add_reflection(by: writer, body: "I steered.")
    sign_in(writer)

    get workspace_memory_path(community, memory)

    expect(invitation).to be_nil
    expect(parsed_page.css("h2").map(&:text)).to include(I18n.t("workspaces.memories.show.reflections"))
    expect(parsed_page.css("[data-actions] a[href='#{edit_workspace_memory_reflection_path(community, memory)}']")).to be_present
  end

  it "doesn't ask the author, whose memory it is, or a reader" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    [ author, member_in(community, preset: "reader") ].each do |viewer|
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(invitation).to be_nil
      expect(ways_to_add(community, memory)).to be_empty
    end
  end
end
