require "rails_helper"

RSpec.describe "Who was there, on a memory's page", type: :request, community_members: true, taking_part: true do
  def panel = parsed_page.at_css("[data-memory-who]")

  def people = panel.css("li").each { |person| person.css("[data-initials]").remove }.map { it.text.squish }

  def wrote(name) = "#{name} #{I18n.t('workspaces.memories.side.wrote_this')}"

  def name_on(part, *names, by:) = names.each { part.mention(by: by, name: it) }

  it "lists everyone named on the story and its photos once, its author first" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, author)
    words = memory.resources.sole
    words.mention(by: author, person: ben).approve!
    name_on(words, "Old Mr Hale", by: author)
    photo = photo_on(memory, by: author, alt_text: "The pier")
    photo.mention(by: author, person: ben).approve!
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(people).to eq([ wrote("Ana Ruiz"), "Ben Okafor", "Old Mr Hale" ])
    expect(parsed_page.at_css("[data-memory-body]").text.squish.scan("Ben Okafor").size).to eq(1)
    expect(parsed_page.at_css("[data-memory-body]").text).not_to include("Old Mr Hale")
  end

  it "says once that the author was there, when they named themselves" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, author)
    memory.resources.sole.mention(by: author, person: author).approve!
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(people).to eq([ wrote("Ana Ruiz") ])
  end

  it "lists only the others when the author wasn't there, and marks none of them as the writer" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, author)
    memory.update!(author_was_there: false)
    memory.resources.sole.mention(by: author, person: author).approve!
    name_on(memory.resources.sole, "Old Mr Hale", by: author)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(people).to eq([ "Old Mr Hale" ])
  end

  it "leads a member to each person's page, and nowhere for a typed name, someone who left, or a guest" do
    community = lakeside
    author, ben, gone = person_in(community, "Ana", "Ruiz"), person_in(community, "Ben", "Okafor"), person_in(community, "Cleo", "Park")
    memory = community_memory(community, author, visible_to_guests: true)
    words = memory.resources.sole
    [ ben, gone ].each { words.mention(by: author, person: it).approve! }
    name_on(words, "Old Mr Hale", by: author)
    membership_of(gone, community).leave!
    links = -> { panel.css("li a").to_h { [ it.text.squish, it["href"] ] } }

    sign_in(member_in(community))
    get workspace_memory_path(community, memory)
    expect(links.call).to eq([ author, ben ].to_h { [ it.full_name, workspace_person_path(community, membership_of(it, community)) ] })

    sign_in(member_in(community, :viewer))
    get workspace_memory_path(community, memory)
    expect(people).to include("Ben Okafor")
    expect(links.call).to be_empty
  end

  it "asks for a name there, once, of whoever may give one" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    names = "a[href='#{workspace_memory_mentions_path(community, memory)}']"

    sign_in(member_in(community))
    get workspace_memory_path(community, memory)
    expect(panel.css(names).size).to eq(1)
    expect(parsed_page.css(names).size).to eq(1)

    sign_in(member_in(community, preset: "reader"))
    get workspace_memory_path(community, memory)
    expect(panel).to be_nil
  end

  it "names nobody when nobody is named, or a name waits for its person" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.resources.sole.mention(by: author, person: member_in(community))
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(people).to be_empty
  end

  it "leaves a name behind the content warning it is under" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.resources.sole.update!(content_warning: "Grief")
    name_on(memory.resources.sole, "Old Mr Hale", by: author)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(people).to be_empty
    expect(parsed_page.at_css("details[data-content-warning]").text).to include("Old Mr Hale")
  end

  it "leaves the names in the fold for someone who blocked the author" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    name_on(memory.resources.sole, "Old Mr Hale", by: author)
    viewer = member_in(community)
    Block.create!(workspace: community, blocker: viewer, blocked: author)
    sign_in(viewer)

    get workspace_memory_path(community, memory)

    expect(panel).to be_nil
    expect(parsed_page.at_css("[data-blocked-fold]").text).to include("Old Mr Hale")
  end
end
