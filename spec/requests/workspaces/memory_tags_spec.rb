require "rails_helper"

# The tags on a memory: what it carries, adding one of the community's words or a new one, and taking one off.
# /docs/developer/tags
RSpec.describe "Tags on a memory", type: :request, community_members: true, taking_part: true do
  def add_tag(name: nil, tag: nil, tag_id: tag&.id, on: "memory", through:, community:)
    post workspace_memory_tags_path(community, through), params: { tagging: { on: on, tag_id: tag_id, name: name } }
  end

  # The words offered, past the first choice, which is typing a new one.
  def choices = parsed_page.css("input[type=radio][name='tagging[tag_id]']").map { |input| input["value"] }.reject(&:empty?).map(&:to_i)

  # How a refusal answers here: back to the community's page, in plain words.
  def expect_turned_away(community:)
    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  def tags_on(key) = parsed_page.at_css("[data-tags-on='#{key}']").css("[data-tagging]").map { |row| row.at_css("[data-tag-name]").text.strip }

  def form_error = parsed_page.at_css("[data-slot='error-summary']")&.text

  describe "the page" do
    it "shows the memory's tags to anyone who can see it" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      memory.tag_with("Spring Musical", by: author)
      sign_in(viewer)

      get workspace_memory_tags_path(community, memory)

      expect(response).to have_http_status(:ok)
      expect(tags_on("memory")).to eq([ "Spring Musical" ])
    end

    it "names each Remove by its word and what it is on, in a sentence" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")

      memory.tag_with("Spring Musical", by: author)
      sign_in(author)

      get workspace_memory_tags_path(community, memory)

      expect(parsed_page.at_css("[data-tagging] button").text.squish)
        .to eq("#{I18n.t('workspaces.memories.tags.index.remove')} #{I18n.t('workspaces.memories.tags.index.remove_what', name: 'Spring Musical', item: 'this memory')}")
    end

    it "offers the words already on what the viewer can see, and none they can't" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      seen = community_memory(community, author).tag_with("1998", by: author).tag
      community_memory(community, author, visibility: "only_me").tag_with("Ana's move", by: author)
      sign_in(viewer)

      get workspace_memory_tags_path(community, memory)

      expect(choices).to eq([ seen.id ])
      expect(parsed_page.text).not_to include("Ana's move")
    end

    it "shows a reader the tags and no form, as their preset doesn't let them tag" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")

      memory.tag_with("1998", by: author)
      sign_in(member_in(community, preset: "reader"))

      get workspace_memory_tags_path(community, memory)

      expect(response).to have_http_status(:ok)
      expect(tags_on("memory")).to eq([ "1998" ])
      expect(parsed_page.at_css("form[data-tag-form]")).to be_nil
    end

    it "offers the form only to the author when the author keeps tagging to themselves" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      memory.update!(tag_rule: "author")

      sign_in(viewer)
      get workspace_memory_tags_path(community, memory)
      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("form[data-tag-form]")).to be_nil

      sign_in(author)
      get workspace_memory_tags_path(community, memory)
      expect(parsed_page.at_css("form[data-tag-form]")).to be_present
    end

    it "takes in the reflection it was opened from, with its own tags" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      reflection.tag_with("Jones Hall", by: viewer)
      sign_in(viewer)

      get workspace_memory_tags_path(community, memory, part: reflection.id)

      expect(tags_on(reflection.id)).to eq([ "Jones Hall" ])
      expect(tags_on("memory")).to be_empty
    end

    it "is not found for a memory the viewer can't see, or one in another community" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      private_one = community_memory(community, author, visibility: "only_me")
      elsewhere = create(:workspace, max_members: 20)
      other = community_memory(elsewhere, member_in(elsewhere))
      sign_in(viewer)

      get workspace_memory_tags_path(community, private_one)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))

      get workspace_memory_tags_path(community, other)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    end
  end

  describe "adding a tag" do
    it "adds a word from the list, saying so and keeping the place on the page" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      word = community_memory(community, author).tag_with("Spring Musical", by: author).tag
      sign_in(viewer)

      add_tag(tag: word, through: memory, community:)

      expect(response).to redirect_to(workspace_memory_tags_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.tags.create.added", name: "Spring Musical"))
      expect(flash[:focus]).to eq("tags-on-memory")
      expect(memory.tags.reload.map(&:name)).to eq([ "Spring Musical" ])
    end

    it "adds a new word to the community, and lands a differently typed one on the word it already has" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      sign_in(viewer)

      add_tag(name: "  Jones   Hall ", through: memory, community:)
      add_tag(name: "jones hall", through: (other = community_memory(community, author)), community:)

      expect(Tag.where(workspace: community).pluck(:name)).to eq([ "Jones Hall" ])
      expect(other.tags.reload.map(&:name)).to eq([ "Jones Hall" ])
    end

    it "lets anyone tag an anonymous memory, since a keyword names nobody, and never shows who added a tag" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      anonymous = community_memory(community, author, anonymous: true)
      anonymous.tag_with("Boathouse", by: author)
      sign_in(viewer)

      add_tag(name: "1998", through: anonymous, community:)
      get workspace_memory_tags_path(community, anonymous)

      expect(anonymous.tags.reload.map(&:name)).to contain_exactly("1998", "Boathouse")
      expect(parsed_page.at_css("[data-tags-on='memory']").text).not_to include("Ana", "Ben")
    end

    it "tags the reflection it was opened from, and nothing on another memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      elsewhere = community_memory(community, author).add_reflection(by: viewer, body: "Another day.")
      sign_in(viewer)

      add_tag(name: "Jones Hall", on: reflection.id, through: memory, community:)
      expect(response).to redirect_to(workspace_memory_tags_path(community, memory, part: reflection.id))
      expect(flash[:focus]).to eq("tags-on-#{reflection.id}")
      expect(reflection.tags.reload.map(&:name)).to eq([ "Jones Hall" ])

      add_tag(name: "Harbor Day", on: elsewhere.id, through: memory, community:)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(elsewhere.tags.reload).to be_empty
    end

    it "asks for a word, and refuses one from the list and a typed one at once" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      word = community_memory(community, author).tag_with("1998", by: author).tag
      sign_in(viewer)

      add_tag(through: memory, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("workspaces.memories.tags.create.choose_a_tag"))

      add_tag(tag: word, name: "Spring Musical", through: memory, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("workspaces.memories.tags.create.one_at_a_time"))
      expect(memory.tags.reload).to be_empty
    end

    it "comes back after 'not both' with no word chosen and the typed one kept, so sending again adds it" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      word = community_memory(community, author).tag_with("1998", by: author).tag
      sign_in(viewer)

      add_tag(tag: word, name: "Spring Musical", through: memory, community:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("input[name='tagging[tag_id]'][checked]")["value"]).to eq("")
      expect(parsed_page.at_css("input[name='tagging[name]']")["value"]).to eq("Spring Musical")
    end

    it "keeps a word from the list chosen when the refusal is about something else" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      word = community_memory(community, author).tag_with("1998", by: author).tag
      Tagging::PER_ITEM.times { |n| memory.tag_with("Word #{n}", by: author) }
      sign_in(viewer)

      add_tag(tag: word, through: memory, community:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("input[name='tagging[tag_id]'][checked]")["value"]).to eq(word.id.to_s)
    end

    it "answers a word that wasn't offered exactly as one not chosen at all, so it says nothing about where it is" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      community_memory(community, author).tag_with("1998", by: author)
      hidden = community_memory(community, author, visibility: "only_me").tag_with("Ana's move", by: author).tag
      other_community = create(:tag, workspace: create(:workspace, max_members: 20))
      sign_in(viewer)

      [ hidden.id, other_community.id, Tag.maximum(:id) + 1 ].each do |id|
        add_tag(tag_id: id, through: memory, community:)

        expect(response).to have_http_status(:unprocessable_content)
        expect(form_error).to include(I18n.t("workspaces.memories.tags.create.choose_a_tag"))
        expect(parsed_page.at_css("input[type=radio][name='tagging[tag_id]'][checked]")["value"]).to eq("")
      end
      expect(memory.tags.reload).to be_empty
    end

    it "says so when a memory holds as many tags as it can" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      Tagging::PER_ITEM.times { |n| memory.tag_with("Word #{n}", by: author) }
      sign_in(viewer)

      add_tag(name: "One more", through: memory, community:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("activerecord.errors.models.tagging.attributes.tag_id.too_many", count: Tagging::PER_ITEM))
    end

    it "keeps a word to sixty characters, and puts each word on once" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      sign_in(viewer)

      add_tag(name: "x" * 61, through: memory, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("workspaces.memories.tags.create.too_long", count: 60))

      add_tag(name: "1998", through: memory, community:)
      add_tag(name: "1998", through: memory, community:)
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("activerecord.errors.models.tagging.attributes.tag_id.taken"))
      expect(memory.tags.reload.map(&:name)).to eq([ "1998" ])
    end

    it "refuses a member whose preset doesn't let them tag" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")

      sign_in(member_in(community, preset: "reader"))

      add_tag(name: "1998", through: memory, community:)

      expect_turned_away(community:)
      expect(Tag.count).to eq(0)
    end

    it "refuses anyone but the author when the author keeps tagging to themselves" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      memory.update!(tag_rule: "author")
      sign_in(viewer)

      add_tag(name: "1998", through: memory, community:)

      expect_turned_away(community:)
      expect(Tag.count).to eq(0)
    end

    it "refuses everyone in an archived community" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")

      memory
      community.update!(archived_at: Time.current)
      sign_in(author)

      add_tag(name: "1998", through: memory, community:)

      expect_turned_away(community:)
      expect(Tag.count).to eq(0)
    end

    it "keeps everyone out of a suspended community" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")

      memory
      community.update!(suspended_at: Time.current)
      sign_in(author)

      add_tag(name: "1998", through: memory, community:)

      expect(response).to redirect_to(workspaces_path)
      expect(flash[:alert]).to eq(I18n.t("workspaces.locked_notice"))
      expect(Tag.count).to eq(0)
    end

    it "slows someone tagging faster than anyone writes" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      sign_in(viewer)
      allow(Rails.cache).to receive(:increment).and_call_original
      allow(Rails.cache).to receive(:increment).with(a_string_including("tags"), any_args).and_return(Workspaces::Memories::TagsController::TAGS_AT_A_TIME + 1)

      add_tag(name: "1998", through: memory, community:)

      expect(response).to redirect_to(workspace_memory_tags_path(community, memory))
      expect(flash[:alert]).to eq(I18n.t("workspaces.memories.tags.create.rate_limited"))
      expect(Tag.count).to eq(0)
    end
  end

  describe "taking a tag off" do
    it "lets whoever added it take it off, naming the word" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      tagging = memory.tag_with("1998", by: viewer)

      sign_in(viewer)

      delete workspace_memory_tag_path(community, memory, tagging)

      expect(response).to redirect_to(workspace_memory_tags_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.tags.destroy.removed", name: "1998"))
      expect(flash[:focus]).to eq("tags-on-memory")
      expect(memory.tags.reload).to be_empty
    end

    it "lets the memory's author take any tag off, and nobody else" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      tagging = memory.tag_with("1998", by: viewer)

      sign_in(member_in(community))
      delete workspace_memory_tag_path(community, memory, tagging)
      expect_turned_away(community:)
      expect(memory.tags.reload).to be_present

      sign_in(author)
      delete workspace_memory_tag_path(community, memory, tagging)
      expect(memory.tags.reload).to be_empty
    end

    it "finds no tag through another memory" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      tagging = memory.tag_with("1998", by: viewer)

      sign_in(viewer)

      delete workspace_memory_tag_path(community, community_memory(community, author), tagging)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(memory.tags.reload).to be_present
    end

    it "keeps tags on in an archived community" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      tagging = memory.tag_with("1998", by: viewer)

      community.update!(archived_at: Time.current)
      sign_in(viewer)

      delete workspace_memory_tag_path(community, memory, tagging)

      expect_turned_away(community:)
      expect(memory.tags.reload).to be_present
    end

    it "keeps tags on in a suspended community" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      tagging = memory.tag_with("1998", by: viewer)

      community.update!(suspended_at: Time.current)
      sign_in(viewer)

      delete workspace_memory_tag_path(community, memory, tagging)

      expect(response).to redirect_to(workspaces_path)
      expect(flash[:alert]).to eq(I18n.t("workspaces.locked_notice"))
      expect(memory.tags.reload).to be_present
    end
  end

  describe "its questions to the database" do
    it "asks the same number for one tag on the memory and its reflection as for five, each with its Remove" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      page = workspace_memory_tags_path(community, memory, part: reflection.id)
      add = ->(range) { range.each { |n| memory.tag_with("Memory word #{n}", by: viewer) && reflection.tag_with("Reflection word #{n}", by: viewer) } }
      sign_in(author)

      add.call(1..1)
      get page
      one = selects_for(page)
      add.call(2..5)
      five = selects_for(page)

      expect(response).to have_http_status(:ok)
      expect(parsed_page.css("[data-tagging] form").size).to eq(10)
      expect(five).to eq(one)
    end
  end

  describe "on the memory's own page" do
    it "shows the memory's tags, and a reflection's under that reflection" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      memory.tag_with("Spring Musical", by: author)
      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      reflection.tag_with("Jones Hall", by: viewer)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(parsed_page.at_css("[data-memory-tags]").text).to include("Spring Musical")
      expect(parsed_page.at_css("[data-memory-tags]").text).not_to include("Jones Hall")
      expect(parsed_page.at_css("[data-reflection='#{reflection.id}'] [data-memory-tags]").text).to include("Jones Hall")
    end

    it "offers adding a tag to whoever may, and not to a reader" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community_memory(community, author, body: "The spring regatta.")
      viewer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(parsed_page.css("a[href='#{workspace_memory_tags_path(community, memory)}']")).to be_present

      sign_in(member_in(community, preset: "reader"))
      get workspace_memory_path(community, memory)
      expect(response).to have_http_status(:ok)
      expect(parsed_page.at_css("[data-memory-body]")).to be_present
      expect(parsed_page.css("a[href='#{workspace_memory_tags_path(community, memory)}']")).to be_empty
    end
  end
end
