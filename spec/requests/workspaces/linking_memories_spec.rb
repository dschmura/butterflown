require "rails_helper"

RSpec.describe "Linking memories", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:upstream_author) { member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz")) }
  let(:upstream) { community_memory(community, upstream_author, body: "The regatta.") }
  let(:writer) { member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor")) }

  def post_following(memory_id, words: "What came after.")
    post workspace_memories_path(community), params: { memory: { visibility: "community", person_ids: [ "" ], follows_memory_id: memory_id,
      own_resources_attributes: { "0" => { kind: "written_reflection", words: words } } } }
  end

  def linked(body: "What came after.", by: writer, to: upstream, **attrs) = following_memory(community, by: by, to: to, body: body, **attrs)

  it "starts a following memory from the upstream's action, preselected, and links it" do
    sign_in(writer)

    get workspace_memory_path(community, upstream)
    action = parsed_page.at_css("a[href='#{new_workspace_memory_path(community, follows: upstream.id)}']")
    expect(action.text.squish).to start_with(I18n.t("workspaces.memories.actions.follow"))
    get new_workspace_memory_path(community, follows: upstream.id)
    select = parsed_page.at_css("select[name='memory[follows_memory_id]']")
    expect(select.at_css("option[selected]")["value"]).to eq(upstream.id.to_s)
    expect(select.at_css("option[selected]").text).to start_with("“The regatta.” – Ana Ruiz")
    hint = parsed_page.at_css("##{select['aria-describedby'].split.first}")
    expect(hint.text).to include("“The regatta.” – Ana Ruiz")
    post_following(upstream.id)

    memory = Memory.unscoped.order(:id).last
    expect(memory.follows_memory_id).to eq(upstream.id)
    expect(response).to redirect_to(workspace_memory_path(community, memory))
  end

  it "offers only memories the author can see, and refuses any other id in the plain words of the form" do
    private_one = community_memory(community, upstream_author, body: "Private.", visibility: "only_me")
    visible = upstream
    sign_in(writer)

    get new_workspace_memory_path(community)
    offered = parsed_page.css("select[name='memory[follows_memory_id]'] option").map { |option| option["value"] }
    expect(offered).to include(visible.id.to_s)
    expect(offered).not_to include(private_one.id.to_s)
    # As their feed shows them: someone they blocked isn't offered.
    blocked_author = member_in(community)
    theirs = community_memory(community, blocked_author, body: "Blocked author's.")
    Block.create!(workspace: community, blocker: writer, blocked: blocked_author)
    get new_workspace_memory_path(community)
    expect(parsed_page.css("select[name='memory[follows_memory_id]'] option").map { |option| option["value"] }).not_to include(theirs.id.to_s)
    get new_workspace_memory_path(community, follows: private_one.id)
    # Nothing is chosen, so the first choice, "Nothing", shows; the memory they can't see isn't there at all.
    expect(parsed_page.css("select[name='memory[follows_memory_id]'] option[selected]")).to be_empty
    expect(response.body).not_to include("Private.")

    post_following(private_one.id)

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']").text).to include(I18n.t("activerecord.errors.models.memory.attributes.follows_memory_id.not_visible"))
  end

  it "changes or clears the link from the author's edit form" do
    memory = linked
    sign_in(writer)

    patch workspace_memory_path(community, memory), params: { memory: { follows_memory_id: "" } }

    expect(memory.reload.follows_memory_id).to be_nil
  end

  it "shows each end only to someone who can see both, and nothing about the rest" do
    shown = linked
    hidden = linked(body: "Only for me.", by: member_in(community), visibility: "only_me")
    viewer = member_in(community)
    sign_in(viewer)

    get workspace_memory_path(community, upstream)
    related = parsed_page.at_css("[data-related-memories]")
    expect(related.css("[data-related-memory]").map { |node| node["data-related-memory"] }).to eq([ shown.id.to_s ])
    expect(response.body).not_to include("Only for me.", workspace_memory_path(community, hidden))
    expect(related.text).not_to match(/\d+ (more|other|hidden)/i)

    get workspace_memory_path(community, shown)
    expect(parsed_page.at_css("[data-follows-from] a[href='#{workspace_memory_path(community, upstream)}']")).to be_present

    upstream.update!(visibility: "only_me")
    get workspace_memory_path(community, shown)
    expect(parsed_page.at_css("[data-follows-from]")).to be_nil
    expect(response.body).not_to include(workspace_memory_path(community, upstream))
  end

  it "offers a photo-only memory in the picker by its description", :photos do
    photo_memory = community.post_memory(author: upstream_author, visibility: "community",
      resources: [ { kind: "photo", alt_text: "Two boats at the dock", photo: { io: StringIO.new(jpeg_with_location), filename: "dock.jpg", content_type: "image/jpeg" } } ]).tap(&:save!)
    sign_in(writer)

    get new_workspace_memory_path(community)

    label = parsed_page.at_css("select[name='memory[follows_memory_id]'] option[value='#{photo_memory.id}']").text
    expect(label).to start_with("Photo: Two boats at the dock – Ana Ruiz")
  end

  it "names each related memory's link apart, even two by one person on one day" do
    linked(body: "The dinner after.")
    linked(body: "The bus home.")
    sign_in(member_in(community))

    get workspace_memory_path(community, upstream)

    names = parsed_page.css("[data-related-memories] [data-memory-card] a").map { |link| link.text.squish }
    expect(names.size).to eq(2)
    expect(names.uniq.size).to eq(2)
    expect(names).to all(start_with(I18n.t("workspaces.memories.read")))
  end

  it "keeps an anonymous end anonymous in both directions" do
    anonymous = community_memory(community, upstream_author, body: "Anonymous words.", anonymous: true)
    memory = linked(to: anonymous)
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("[data-follows-from]").text).to include(I18n.t("memories.credit.anonymous"))
    expect(response.body).not_to include("Ana Ruiz")
  end

  it "lets the upstream author remove a link, keeps the downstream, refuses that pair again, and lets nobody else" do
    memory = linked
    link = MemoryLink.active.sole

    sign_in(writer)
    get workspace_memory_path(community, upstream)
    expect(parsed_page.at_css("form[action='#{workspace_memory_link_path(community, upstream, link)}']")).to be_nil
    delete workspace_memory_link_path(community, upstream, link)
    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    expect(link.reload.removed_at).to be_nil

    sign_in(upstream_author)
    get workspace_memory_path(community, upstream)
    expect(parsed_page.at_css("form[action='#{workspace_memory_link_path(community, upstream, link)}']")).to be_present
    delete workspace_memory_link_path(community, upstream, link)
    expect(response).to redirect_to(workspace_memory_path(community, upstream, anchor: "related-heading"))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.links.destroy.removed"))
    expect(memory.reload.follows_memory_id).to be_nil

    sign_in(writer)
    patch workspace_memory_path(community, memory), params: { memory: { follows_memory_id: upstream.id } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.text).to include(I18n.t("activerecord.errors.models.memory.attributes.follows_memory_id.removed_by_upstream"))
  end

  describe "taking a link off, refused exactly like a link that doesn't exist" do
    def answer_to(link_id)
      delete workspace_memory_link_path(community, upstream, link_id)
      [ response.status, response.location, flash[:alert] ]
    end

    it "answers a viewer who isn't the upstream author the same for a real link and a made-up one" do
      linked
      sign_in(member_in(community))

      expect(answer_to(MemoryLink.sole.id)).to eq(answer_to(MemoryLink.maximum(:id) + 1000))
      expect(MemoryLink.active.count).to eq(1)
    end

    it "answers the upstream author the same for a link from a memory they can't see as for a made-up one" do
      hidden = linked(by: member_in(community), body: "Hidden from the upstream author.")
      Block.create!(workspace: community, blocker: hidden.author, blocked: upstream_author)
      sign_in(upstream_author)

      real = answer_to(MemoryLink.sole.id)
      expect(real).to eq(answer_to(MemoryLink.maximum(:id) + 1000))
      expect(real.last).to eq(I18n.t("errors.not_found"))
      expect(MemoryLink.active.count).to eq(1)
    end
  end

  it "says a blocked author's memory can't be followed in the same words as one that doesn't exist" do
    blocked_author = member_in(community)
    theirs = community_memory(community, blocked_author)
    Block.create!(workspace: community, blocker: writer, blocked: blocked_author)
    sign_in(writer)

    messages = [ theirs.id, Memory.unscoped.maximum(:id) + 1000 ].map do |memory_id|
      post_following(memory_id)
      parsed_page.at_css("[data-slot='error-summary']").text.squish
    end

    expect(messages.uniq.size).to eq(1)
    expect(messages.first).to include(I18n.t("activerecord.errors.models.memory.attributes.follows_memory_id.not_visible"))
  end

  it "asks the database the same number of questions for a picker of one memory as of five" do
    sign_in(writer)
    upstream
    count = lambda do
      total = 0
      counter = ->(*, payload) { total += 1 if payload[:sql].lstrip.start_with?("SELECT") }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get new_workspace_memory_path(community, follows: upstream.id) }
      total
    end
    count.call
    one = count.call
    4.times { |n| community_memory(community, member_in(community), body: "More #{n}.") }
    five = count.call

    expect(parsed_page.css("select[name='memory[follows_memory_id]'] option").size).to eq(6)
    expect(five).to eq(one)
  end

  it "asks the database the same number of questions for one following memory as for five" do
    sign_in(member_in(community))
    linked
    get workspace_memory_path(community, upstream)
    count = lambda do
      total = 0
      counter = ->(*, payload) { total += 1 if payload[:sql].lstrip.start_with?("SELECT") }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get workspace_memory_path(community, upstream) }
      total
    end
    one = count.call
    4.times { |n| linked(body: "Another #{n}.", by: member_in(community)) }
    five = count.call

    expect(parsed_page.css("[data-related-memory]").size).to eq(5)
    expect(five).to eq(one)
  end
end
