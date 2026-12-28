require "rails_helper"

RSpec.describe "A memory's page with nothing added to it yet", type: :request, community_members: true, taking_part: true do
  def reflections = parsed_page.at_css("[data-no-reflections]")

  it "says so in a line each, and lets whoever may reflect add theirs from there" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(reflections.at_css("p").text).to eq(I18n.t("workspaces.memories.show.no_reflections"))
    expect(reflections.at_css("a")["href"]).to eq(new_workspace_memory_reflection_path(community, memory))
    expect(parsed_page.at_css("[data-memory-comments] p").text.strip).to eq(I18n.t("workspaces.memories.show.no_comments"))
    expect(parsed_page.text).not_to include(I18n.t("workspaces.memories.show.reflections_lede"))
  end

  it "doesn't ask the author, whose memory it is, or a reader" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    [ author, member_in(community, preset: "reader") ].each do |viewer|
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(reflections.css("a")).to be_empty
    end
  end
end
