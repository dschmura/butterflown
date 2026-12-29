require "rails_helper"

# Naming who was there from the memory's own form. Each name is a mention. /docs/developer/mentions
RSpec.describe "Who was there, on a memory's form", type: :request, community_members: true, taking_part: true do
  def words(body = "The regatta.") = { "0" => { kind: "written_reflection", words: body } }

  def post_memory_naming(community, people: [], others: "", **attrs)
    post workspace_memories_path(community), params: { memory: {
      visibility: "community", own_resources_attributes: words, who_ids: [ "", *people.map(&:id) ], who_others: others, **attrs
    } }
    Memory.order(:id).last
  end

  def save_naming(memory, people: [], others: "", **attrs)
    patch workspace_memory_path(memory.workspace, memory), params: { memory: { who_ids: [ "", *people.map(&:id) ], who_others: others, **attrs } }
  end

  def mentions_on(memory) = Mention.joins(:memory_resource).where(memory_resources: { memory_id: memory.id }).order(:id)

  it "mentions each member picked and each name typed, on the author's words" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    sign_in(author)

    memory = post_memory_naming(community, people: [ ana ], others: "Old Mr Hale,  Bea , old mr hale")

    expect(mentions_on(memory).filter_map(&:mentioned_user)).to contain_exactly(ana)
    expect(mentions_on(memory).filter_map(&:typed_name)).to contain_exactly("Old Mr Hale", "Bea")
    expect(mentions_on(memory).map(&:mentioned_by).uniq).to eq([ author ])
    expect(mentions_on(memory).map(&:memory_resource).uniq).to eq([ memory.resources.first ])
    expect(mentions_on(memory).find_by(mentioned_user: ana)).to be_pending
  end

  it "takes it that the author was there until they say not, and offers them in no list" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    sign_in(author)

    get new_workspace_memory_path(community)
    ticked = parsed_page.at_css("input[type=checkbox][name='memory[author_was_there]']").key?("checked")
    offered = parsed_page.css("input[name='memory[who_ids][]'][type=checkbox]").map { |box| box["value"].to_i }
    told, there = [ "0", "1" ].map { |answer| post_memory_naming(community, people: [ ana ], author_was_there: answer) }

    expect(ticked).to be(true)
    expect(offered).to eq([ ana.id ])
    expect([ told, there ].map(&:author_was_there)).to eq([ false, true ])
    expect(mentions_on(there).map(&:mentioned_user)).to eq([ ana ])
  end

  it "takes the author's mentions of themselves off with it, and leaves them on while it is ticked" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.resources.first.mention(by: author, person: author)
    sign_in(author)

    left = [ "1", "0" ].map do |answer|
      save_naming(memory, author_was_there: answer)
      mentions_on(memory).count
    end

    expect(left).to eq([ 1, 0 ])
  end

  it "leaves a mention the author made of themselves after unticking the box, when they save something else" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author).tap { it.update!(author_was_there: false) }
    memory.resources.first.mention(by: author, person: author)
    sign_in(author)

    save_naming(memory, author_was_there: "0", title: "The regatta")

    expect(memory.reload.title).to eq("The regatta")
    expect(mentions_on(memory).count).to eq(1)
  end

  it "sends an author who types their own name to the box" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    sign_in(author)

    post_memory_naming(community, others: "ana ruiz")

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']").text).to include(I18n.t("activerecord.errors.models.memory.attributes.who_others.is_the_author", name: "Ana Ruiz"))
  end

  it "takes a form opened before the box was there, with the author ticked in the list" do
    community = lakeside
    author = member_in(community)
    sign_in(author)

    memory = post_memory_naming(community, people: [ author ])

    expect(memory).to be_author_was_there
    expect(mentions_on(memory)).to be_empty
  end

  it "lets someone named see a memory shared with others, and nobody while it is a draft" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    sign_in(author)

    shared = post_memory_naming(community, people: [ ana ], visibility: "specific_people", person_ids: [ ben.id ])
    draft = post_memory_naming(community, people: [ ana ], visibility: "only_me")

    expect(Memory.visible_to(ana)).to include(shared)
    expect(Memory.visible_to(ana)).not_to include(draft)
    expect(mentions_on(draft).first.expires_at).to be_nil
  end

  it "shows on the form who is named, and takes off only who was unticked, keeping the others' answers" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, author)
    kept = memory.resources.first.mention(by: author, person: ana).tap(&:unname!)
    memory.resources.first.mention(by: author, person: ben)
    memory.resources.first.mention(by: author, name: "Old Mr Hale")
    sign_in(author)

    get edit_workspace_memory_path(community, memory)
    ticked = parsed_page.css("input[name='memory[who_ids][]'][checked]").map { |box| box["value"].to_i }
    typed = parsed_page.at_css("input[name='memory[who_others]']")["value"]
    save_naming(memory, people: [ ana ], others: "")

    expect(ticked).to contain_exactly(ana.id, ben.id)
    expect(typed).to eq("Old Mr Hale")
    expect(mentions_on(memory)).to eq([ kept ])
    expect(kept.reload).to be_unnamed
  end

  it "leaves alone what others mentioned, and people the form can't offer" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    gone = person_in(community, "Gil", "Marsh")
    memory = community_memory(community, author)
    memory.resources.first.mention(by: member_in(community), person: ana)
    memory.resources.first.mention(by: author, person: gone)
    Block.create!(blocker: author, blocked: gone, workspace: community)
    sign_in(author)

    save_naming(memory)

    expect(mentions_on(memory).map(&:mentioned_user)).to contain_exactly(ana, gone)
  end

  it "takes on a mention someone else made of a person the author names too, with the answer it has" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, author)
    memory.resources.first.mention(by: member_in(community), person: ana).approve!
    sign_in(author)

    save_naming(memory, people: [ ana ])

    expect(mentions_on(memory).map { |mention| [ mention.mentioned_user, mention.mentioned_by, mention.state ] }).to eq([ [ ana, author, "approved" ] ])
  end

  it "keeps the names, and their answers, when the part they were on is removed" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, author)
    photo = photo_on(memory, by: author, alt_text: "The dock")
    photo.mention(by: author, person: ana).unname!
    sign_in(author)

    save_naming(memory, people: [ ana ], own_resources_attributes: { "1" => { id: photo.id, _destroy: "1" } })

    expect(MemoryResource.exists?(photo.id)).to be(false)
    expect(mentions_on(memory).map { |mention| [ mention.mentioned_user, mention.state ] }).to eq([ [ ana, "unnamed" ] ])
  end

  it "refuses a typed name that is a member's, a name too long, too many at once, and anyone not offered" do
    community = lakeside
    author = member_in(community)
    person_in(community, "Ana", "Ruiz")
    stranger = create(:user)
    sign_in(author)
    errors = "activerecord.errors.models.memory.attributes"

    refusals = {
      { others: "ana  ruiz" } => I18n.t("#{errors}.who_others.is_a_member", name: "Ana Ruiz"),
      { others: "x" * 101 } => I18n.t("#{errors}.who_others.too_long", count: 100),
      { others: (1..31).map { |n| "Guest #{n}" }.join(",") } => I18n.t("#{errors}.who_others.too_many", count: 30),
      { people: [ stranger ] } => I18n.t("#{errors}.who_ids.not_mentionable")
    }
    said = refusals.map do |given, message|
      post_memory_naming(community, **given)
      [ response.status, parsed_page.at_css("[data-slot='error-summary']").text.include?(message) ]
    end

    expect(said).to all(eq([ 422, true ]))
    expect(Memory.count).to eq(0)
  end

  it "names nobody on an anonymous memory" do
    community = lakeside
    community.update!(anonymous_posting: true)
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    sign_in(author)

    memory = post_memory_naming(community, people: [ ana ], others: "Old Mr Hale", anonymous: "1")

    expect(memory).to be_anonymous
    expect(mentions_on(memory)).to be_empty
  end

  it "offers no names to someone whose place here doesn't let them mention anyone, and takes none from them" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, author)
    community.memberships.find_by(user: author).update!(preset: "reader")
    sign_in(author)

    get edit_workspace_memory_path(community, memory)
    fields = parsed_page.css("[name='memory[author_was_there]'], [name^='memory[who_']")
    save_naming(memory, people: [ ana ], author_was_there: "0")

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(fields).to be_empty
    expect(memory.reload).to be_author_was_there
    expect(mentions_on(memory)).to be_empty
  end
end
