require "rails_helper"

RSpec.describe "The side column on a memory's page", type: :request, community_members: true, taking_part: true do
  def side = parsed_page.at_css("[data-memory-side]")

  def carnival_in(community, author, **words)
    community_memory(community, author, **words).tap { it.update!(title: "Winter Carnival", happened: "1987-24", place: "The pond") }
  end

  it "gives when, where and the tags" do
    community = lakeside
    author = member_in(community)
    memory = carnival_in(community, author)
    memory.tag_with("Spring Musical", by: author)
    sign_in(member_in(community, preset: "reader"))

    get workspace_memory_path(community, memory)

    expect(side.css("h2").map { it.text.strip }).to eq([ I18n.t("workspaces.memories.side.when_and_where"),
      I18n.t("workspaces.memories.side.tags"), I18n.t("workspaces.memories.side.audience") ])
    expect(side.text.squish).to include("Winter 1987").and include("The pond").and include("Spring Musical")
  end

  it "names only what its author gave" do
    community = lakeside
    memory = community_memory(community, member_in(community)).tap { it.update!(place: "The pond") }
    sign_in(member_in(community, preset: "reader"))

    get workspace_memory_path(community, memory)

    expect(side.css("h2").map { it.text.strip }).to eq([ I18n.t("workspaces.memories.side.where"), I18n.t("workspaces.memories.side.audience") ])
  end

  it "says there are no tags to someone who may add one" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(side.at_css("turbo-frame#tags-on-memory").text.squish).to start_with(I18n.t("workspaces.memories.side.no_tags"))
  end

  it "opens the tags from their own panel, not from under the story" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    tags_page = workspace_memory_tags_path(community, memory)
    sign_in(author)

    get workspace_memory_path(community, memory)

    expect(parsed_page.css("a[href='#{tags_page}']").map { [ it.text.squish, it["data-turbo-frame"] ] })
      .to eq([ [ I18n.t("workspaces.memories.side.add_tag"), "tags-on-memory" ] ])
    expect(side.at_css("a[href='#{tags_page}']")).to be_present

    memory.tag_with("Spring Musical", by: author)
    get workspace_memory_path(community, memory)

    expect(side.at_css("a[href='#{tags_page}']").text.squish).to eq(I18n.t("workspaces.memories.side.change_tags"))
  end

  it "leaves a reader the tags and no way to change them" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author).tap { it.tag_with("Spring Musical", by: author) }
    sign_in(member_in(community, preset: "reader"))

    get workspace_memory_path(community, memory)

    expect(side.text).to include("Spring Musical")
    expect(side.at_css("a[href='#{workspace_memory_tags_path(community, memory)}']")).to be_nil
  end

  it "always allows for someone named, so it never tells whether a guest was" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(side.at_css("[data-memory-audience] p").text).to eq(I18n.t("workspaces.memories.side.audience_community", community: community.name))
  end

  it "always says who can see it, in words that suit who is reading" do
    community = lakeside
    author = member_in(community)
    friend = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ],
      visibility: "specific_people", person_ids: [ friend.id ]).tap(&:save!)
    line = -> { side.at_css("[data-memory-audience] p").text }

    sign_in(friend)
    get workspace_memory_path(community, memory)
    expect(line.call).to eq(I18n.t("workspaces.memories.side.audience_theirs"))

    sign_in(author)
    get workspace_memory_path(community, memory)
    expect(line.call).to eq(I18n.t("workspaces.memories.side.audience_yours"))

    memory.update!(visibility: "community")
    get workspace_memory_path(community, memory)
    expect(line.call).to eq(I18n.t("workspaces.memories.side.audience_community_yours", community: community.name))

    memory.update!(visible_to_guests: true)
    get workspace_memory_path(community, memory)
    expect(line.call).to eq(I18n.t("workspaces.memories.side.audience_guests", community: community.name))
    expect(side.css("[data-memory-audience] a")).to be_empty
  end

  it "tells its author nobody else sees it while the admins have it hidden, and only while they do" do
    community = lakeside
    author = member_in(community)
    admin = member_in(community, :admin)
    memory = community_memory(community, author)
    flag = flag_on(memory, by: member_in(community))
    line = -> { get(workspace_memory_path(community, memory)).then { side.at_css("[data-memory-audience] p").text } }
    sign_in(author)
    shared = I18n.t("workspaces.memories.side.audience_community_yours", community: community.name)

    expect(line.call).to eq(shared)
    flag.hide_now!(by: admin)
    expect(line.call).to eq(I18n.t("workspaces.memories.side.audience_hidden"))
    flag.resolve!("kept", by: admin)
    expect(line.call).to eq(shared)
  end

  it "leaves when and where behind a content warning" do
    community = lakeside
    memory = carnival_in(community, member_in(community))
    memory.resources.sole.update!(content_warning: "Grief")
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(side.text).not_to match(/1987|The pond/)
    expect(parsed_page.at_css("details[data-content-warning]").text).to include("The pond")
  end

  it "leaves everything behind the fold for someone who blocked the author" do
    community = lakeside
    author = member_in(community)
    memory = carnival_in(community, author)
    memory.tag_with("Spring Musical", by: author)
    viewer = member_in(community)
    Block.create!(workspace: community, blocker: viewer, blocked: author)
    sign_in(viewer)

    get workspace_memory_path(community, memory)

    expect(side).to be_nil
    expect(parsed_page.at_css("[data-blocked-fold]").text).to include("The pond").and include("Spring Musical")
  end
end
