require "rails_helper"

# The people in a memory: who is mentioned on each part, mentioning someone, and taking a mention off.
# /docs/developer/mentions
RSpec.describe "People in a memory", type: :request, community_members: true, taking_part: true do
  def mention(person: nil, name: nil, part:, through: part.memory, community:, **extra)
    post workspace_memory_mentions_path(community, through),
      params: { mention: { memory_resource_id: part.id, mentioned_user_id: person&.id, typed_name: name }, **extra }
  end

  def choices = parsed_page.css("input[type=radio][name='mention[mentioned_user_id]']").map { |input| input["value"].to_i }

  describe "the page" do
    it "names who is in each part for anyone who can see the memory, and nobody waiting to answer" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      words.mention(by: author, person: cleo).approve!
      words.mention(by: author, person: viewer)
      sign_in(member_in(community))

      get workspace_memory_mentions_path(community, memory)

      people = parsed_page.at_css("[data-mentions-on='#{words.id}']").text
      expect(people).to include("Cleo Park")
      expect(people).not_to include("Ben Okafor")
    end

    it "offers the author everyone in the community, themselves first, less anyone they blocked" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      blocked = member_in(community)
      Block.create!(blocker: author, blocked: blocked, workspace: community)
      cleo
      sign_in(author)

      get workspace_memory_mentions_path(community, memory)

      expect(choices.first).to eq(author.id)
      expect(choices).to include(cleo.id)
      expect(choices).not_to include(blocked.id)
    end

    it "offers anyone else only the people who can already see the memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      private_one = community_memory(community, author, visibility: "specific_people", person_ids: [ viewer.id ])
      cleo
      sign_in(viewer)

      get workspace_memory_mentions_path(community, private_one)

      expect(choices).to contain_exactly(viewer.id, author.id)
    end

    it "offers no form to someone whose preset doesn't let them mention, or on an anonymous memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")

      sign_in(member_in(community, preset: "reader"))
      get workspace_memory_mentions_path(community, memory)
      expect(parsed_page.at_css("form[data-mention-form]")).to be_nil

      anonymous = community_memory(community, author, anonymous: true)
      sign_in(author)
      get workspace_memory_mentions_path(community, anonymous)
      expect(parsed_page.at_css("form[data-mention-form]")).to be_nil
    end

    it "says a private memory's mentions stay quiet until it is shared" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))

      draft = community_memory(community, author, visibility: "only_me")
      sign_in(author)

      get workspace_memory_mentions_path(community, draft)

      expect(parsed_page.text).to include(I18n.t("workspaces.memories.mentions.index.only_me"))
    end

    it "never opens for someone who can't see the memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      draft = community_memory(community, author, visibility: "only_me")
      sign_in(viewer)

      get workspace_memory_mentions_path(community, draft)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    end
  end

  describe "mentioning someone" do
    it "asks the person first when they approve their mentions, and names them at once when they're okay appearing" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      community.memberships.find_by(user: viewer).update!(mention_setting: "okay")
      sign_in(author)

      mention(person: cleo, part: words, community:)
      expect(response).to redirect_to(workspace_memory_mentions_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.mentions.create.asked", name: "Cleo Park"))
      expect(words.mentions.find_by(mentioned_user: cleo)).to be_pending

      mention(person: viewer, part: words, community:)
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.mentions.create.named", name: "Ben Okafor"))
      expect(words.mentions.find_by(mentioned_user: viewer)).to be_approved
    end

    it "names someone who isn't a member by the name typed" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first

      sign_in(author)

      mention(name: "Coach Dev", part: words, community:)

      expect(words.mentions.sole).to have_attributes(typed_name: "Coach Dev", state: "approved")
    end

    it "offers the member when a typed name is a member's, and saves nothing" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      cleo
      sign_in(author)

      mention(name: "  cleo park ", part: words, community:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.text).to include(I18n.t("workspaces.memories.mentions.create.is_a_member", name: "Cleo Park"))
      expect(parsed_page.at_css("input[name='mention[mentioned_user_id]'][value='#{cleo.id}'][checked]")).to be_present
      expect(Mention.count).to eq(0)
    end

    it "answers a mention of someone who blocked the author exactly as any other, and never shows their name" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      Block.create!(blocker: cleo, blocked: author, workspace: community)
      sign_in(author)

      mention(person: cleo, part: words, community:)

      expect(response).to redirect_to(workspace_memory_mentions_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.mentions.create.asked", name: "Cleo Park"))
      follow_redirect!
      expect(parsed_page.at_css("[data-mentions-on='#{words.id}']").text)
        .to include(I18n.t("workspaces.memories.mentions.index.seen.added_by_you"))
      get workspace_memory_path(community, memory)
      expect(parsed_page.text).not_to include("Cleo Park")
    end

    it "takes only a person from the list: anyone else gets the answer a non-member gets" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first

      stranger = create(:membership, workspace: create(:workspace)).user
      sign_in(author)

      get workspace_memory_mentions_path(community, memory)
      expect(choices).not_to include(stranger.id)

      mention(person: stranger, part: words, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("[data-slot='error-summary']").text).to include(I18n.t("workspaces.memories.mentions.create.not_mentionable"))

      get new_workspace_memory_mention_path(community, memory, mention: { memory_resource_id: words.id, mentioned_user_id: stranger.id })
      expect(response).to redirect_to(workspace_memory_mentions_path(community, memory))
      expect(Mention.count).to eq(0)
    end

    it "refuses anything on an anonymous memory, its author's own mention included" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))

      anonymous = community_memory(community, author, anonymous: true)
      sign_in(author)

      mention(name: "Coach Dev", part: anonymous.resources.first, community:)

      expect_refused_on_community_page(community)
      expect(Mention.count).to eq(0)
    end

    it "slows someone mentioning faster than anyone writes" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first

      sign_in(author)
      allow(Rails.cache).to receive(:increment).and_call_original
      allow(Rails.cache).to receive(:increment).with(a_string_including("mentions"), any_args).and_return(Workspaces::Memories::MentionsController::MENTIONS_AT_A_TIME + 1)

      mention(name: "Coach Dev", part: words, community:)

      expect(response).to redirect_to(workspace_memory_mentions_path(community, memory))
      expect(flash[:alert]).to eq(I18n.t("workspaces.memories.mentions.create.rate_limited"))
      expect(Mention.count).to eq(0)
    end

    it "asks for a person or a name, and refuses both at once" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      sign_in(author)

      mention(part: words, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.text).to include(I18n.t("workspaces.memories.mentions.create.choose_someone"))

      mention(person: cleo, name: "Coach Dev", part: words, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(Mention.count).to eq(0)
    end

    it "tells the author first when the person can't see the memory yet, and lets them see it once confirmed" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      private_one = community_memory(community, author, visibility: "specific_people", person_ids: [ viewer.id ])
      sign_in(author)

      mention(person: cleo, part: private_one.resources.first, community:)
      follow_redirect!
      expect(parsed_page.text).to include(I18n.t("workspaces.memories.mentions.new.lede", name: "Cleo Park"))
      expect(Mention.count).to eq(0)

      mention(person: cleo, part: private_one.resources.first, confirmed: "1", community:)
      expect(response).to redirect_to(workspace_memory_mentions_path(community, private_one))
      expect(Memory.visible_to(cleo)).to include(private_one)
    end

    it "asks nothing when the person can already see it, or of anyone but the author" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      sign_in(author)
      get new_workspace_memory_mention_path(community, memory, mention: { memory_resource_id: words.id, mentioned_user_id: cleo.id })
      expect(response).to redirect_to(workspace_memory_mentions_path(community, memory))

      private_one = community_memory(community, author, visibility: "specific_people", person_ids: [ viewer.id ])
      sign_in(viewer)
      get new_workspace_memory_mention_path(community, private_one, mention: { memory_resource_id: private_one.resources.first.id, mentioned_user_id: cleo.id })
      expect(response).to redirect_to(workspace_memory_mentions_path(community, private_one))
    end

    it "answers anyone else mentioning a person who can't see the memory as for a non-member, saying nothing of the audience" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      private_one = community_memory(community, author, visibility: "specific_people", person_ids: [ viewer.id ])
      sign_in(viewer)

      mention(person: cleo, part: private_one.resources.first, community:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("[data-slot='error-summary']").text).to include(I18n.t("workspaces.memories.mentions.create.not_mentionable"))
      expect(Mention.count).to eq(0)
    end

    it "mentions someone on a reflection reached from it" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      sign_in(viewer)

      get workspace_memory_mentions_path(community, memory, part: reflection.id)
      expect(parsed_page.at_css("[data-mentions-on='#{reflection.id}']")).to be_present
      mention(person: cleo, part: reflection, community:)

      expect(reflection.mentions.sole.mentioned_user).to eq(cleo)
    end

    it "finds no part outside this memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      elsewhere = community_memory(community, author).resources.first
      sign_in(author)

      mention(person: cleo, part: elsewhere, through: memory, community:)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    end

    it "refuses when the author keeps mentioning to themselves, and in a community that is read-only" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      memory.update!(tag_rule: "author")
      sign_in(viewer)
      mention(person: cleo, part: words, community:)
      expect_refused_on_community_page(community)

      memory.update!(tag_rule: "viewers")
      community.update!(archived_at: Time.current)
      mention(person: cleo, part: words, community:)
      expect_refused_on_community_page(community)
      expect(Mention.count).to eq(0)
    end
  end

  describe "on the memory's own page" do
    it "drops a name once its person takes it off" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      mention = words.mention(by: author, person: cleo).tap(&:approve!)
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(parsed_page.text).to include("Cleo Park")

      mention.unname!
      get workspace_memory_path(community, memory)
      expect(parsed_page.text).not_to include("Cleo Park")
    end

    it "drops a name under a block between its person and the author, either way" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      words.mention(by: author, person: cleo).approve!
      sign_in(viewer)

      [ [ author, cleo ], [ cleo, author ] ].each do |blocker, blocked|
        block = Block.create!(blocker: blocker, blocked: blocked, workspace: community)
        get workspace_memory_path(community, memory)
        expect(parsed_page.text).not_to include("Cleo Park")
        block.destroy!
      end
    end
  end

  describe "taking a mention off" do
    it "lets whoever added it, or the memory's author, take it off, and nobody else" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      by_viewer = words.mention(by: viewer, person: cleo)
      typed = words.mention(by: viewer, name: "Coach Dev")

      sign_in(member_in(community))
      delete workspace_memory_mention_path(community, memory, by_viewer)
      expect_refused_on_community_page(community)

      sign_in(viewer)
      delete workspace_memory_mention_path(community, memory, by_viewer)
      expect(response).to redirect_to(workspace_memory_mentions_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.mentions.destroy.removed"))

      sign_in(author)
      delete workspace_memory_mention_path(community, memory, typed)
      expect(Mention.count).to eq(0)
    end

    it "finds no mention through another memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      other = community_memory(community, author)
      on_other = other.resources.first.mention(by: author, person: cleo)
      sign_in(author)

      delete workspace_memory_mention_path(community, memory, on_other)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(on_other.reload).to be_persisted
    end
  end
end
