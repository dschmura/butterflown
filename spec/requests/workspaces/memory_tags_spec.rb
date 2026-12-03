require "rails_helper"

# The tags on a memory: what it carries, adding one of the community's words or a new one, and taking one off.
# /docs/developer/tags
RSpec.describe "Tags on a memory", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:author) { member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz")) }
  let(:memory) { community_memory(community, author, body: "The spring regatta.") }
  let(:viewer) { member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor")) }

  def add_tag(name: nil, tag: nil, on: "memory", through: memory)
    post workspace_memory_tags_path(community, through), params: { tagging: { on: on, tag_id: tag&.id, name: name } }
  end

  def choices = parsed_page.css("input[type=radio][name='tagging[tag_id]']").map { |input| input["value"].to_i }

  def tags_on(key) = parsed_page.at_css("[data-tags-on='#{key}']").css("[data-tagging]").map { |row| row.at_css("[data-tag-name]").text.strip }

  def form_error = parsed_page.at_css("[data-slot='error-summary']")&.text

  describe "the page" do
    it "shows the memory's tags to anyone who can see it" do
      memory.tag_with("Spring Musical", by: author)
      sign_in(viewer)

      get workspace_memory_tags_path(community, memory)

      expect(response).to have_http_status(:ok)
      expect(tags_on("memory")).to eq([ "Spring Musical" ])
    end

    it "offers the words already on what the viewer can see, and none they can't" do
      seen = community_memory(community, author).tag_with("1998", by: author).tag
      community_memory(community, author, visibility: "only_me").tag_with("Ana's move", by: author)
      sign_in(viewer)

      get workspace_memory_tags_path(community, memory)

      expect(choices).to eq([ seen.id ])
      expect(parsed_page.text).not_to include("Ana's move")
    end

    it "offers no form to someone whose preset doesn't let them tag, or to anyone but the author when the author keeps tagging" do
      sign_in(member_in(community, preset: "reader"))
      get workspace_memory_tags_path(community, memory)
      expect(parsed_page.at_css("form[data-tag-form]")).to be_nil

      memory.update!(tag_rule: "author")
      sign_in(viewer)
      get workspace_memory_tags_path(community, memory)
      expect(parsed_page.at_css("form[data-tag-form]")).to be_nil
    end

    it "takes in the reflection it was opened from, with its own tags" do
      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      reflection.tag_with("Jones Hall", by: viewer)
      sign_in(viewer)

      get workspace_memory_tags_path(community, memory, part: reflection.id)

      expect(tags_on(reflection.id)).to eq([ "Jones Hall" ])
      expect(tags_on("memory")).to be_empty
    end

    it "is not found for a memory the viewer can't see, or one in another community" do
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
      word = community_memory(community, author).tag_with("Spring Musical", by: author).tag
      sign_in(viewer)

      add_tag(tag: word)

      expect(response).to redirect_to(workspace_memory_tags_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.tags.create.added", name: "Spring Musical"))
      expect(flash[:focus]).to eq("tags-on-memory")
      expect(memory.tags.reload.map(&:name)).to eq([ "Spring Musical" ])
    end

    it "adds a new word to the community, and lands a differently typed one on the word it already has" do
      sign_in(viewer)

      add_tag(name: "  Jones   Hall ")
      add_tag(name: "jones hall", through: (other = community_memory(community, author)))

      expect(Tag.where(workspace: community).pluck(:name)).to eq([ "Jones Hall" ])
      expect(other.tags.reload.map(&:name)).to eq([ "Jones Hall" ])
    end

    it "lets anyone tag an anonymous memory, as a keyword names nobody" do
      anonymous = community_memory(community, author, anonymous: true)
      sign_in(viewer)

      add_tag(name: "1998", through: anonymous)

      expect(anonymous.tags.reload.map(&:name)).to eq([ "1998" ])
    end

    it "tags the reflection it was opened from, and nothing on another memory" do
      reflection = memory.add_reflection(by: viewer, body: "I was in the second boat.")
      elsewhere = community_memory(community, author).add_reflection(by: viewer, body: "Another day.")
      sign_in(viewer)

      add_tag(name: "Jones Hall", on: reflection.id)
      expect(response).to redirect_to(workspace_memory_tags_path(community, memory, part: reflection.id))
      expect(flash[:focus]).to eq("tags-on-#{reflection.id}")
      expect(reflection.tags.reload.map(&:name)).to eq([ "Jones Hall" ])

      add_tag(name: "Harbor Day", on: elsewhere.id)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(elsewhere.tags.reload).to be_empty
    end

    it "asks for a word, and refuses one from the list and a typed one at once" do
      word = community_memory(community, author).tag_with("1998", by: author).tag
      sign_in(viewer)

      add_tag
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("workspaces.memories.tags.create.choose_a_tag"))

      add_tag(tag: word, name: "Spring Musical")
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("workspaces.memories.tags.create.one_at_a_time"))
      expect(memory.tags.reload).to be_empty
    end

    it "answers a word that wasn't offered exactly as one not chosen at all, so it says nothing about where it is" do
      hidden = community_memory(community, author, visibility: "only_me").tag_with("Ana's move", by: author).tag
      other_community = create(:tag, workspace: create(:workspace, max_members: 20))
      sign_in(viewer)

      [ hidden, other_community ].each do |word|
        add_tag(tag: word)

        expect(response).to have_http_status(:unprocessable_content)
        expect(form_error).to include(I18n.t("workspaces.memories.tags.create.choose_a_tag"))
      end
      expect(memory.tags.reload).to be_empty
    end

    it "keeps a word to sixty characters, and puts each word on once" do
      sign_in(viewer)

      add_tag(name: "x" * 61)
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("workspaces.memories.tags.create.too_long", count: 60))

      add_tag(name: "1998")
      add_tag(name: "1998")
      expect(response).to have_http_status(:unprocessable_content)
      expect(form_error).to include(I18n.t("activerecord.errors.models.tagging.attributes.tag_id.taken"))
      expect(memory.tags.reload.map(&:name)).to eq([ "1998" ])
    end

    it "refuses a member whose preset doesn't let them tag, the author's rule, and an archived community" do
      sign_in(member_in(community, preset: "reader"))
      add_tag(name: "1998")
      expect_refused(community)

      memory.update!(tag_rule: "author")
      sign_in(viewer)
      add_tag(name: "1998")
      expect_refused(community)

      memory.update!(tag_rule: "viewers")
      community.update!(archived_at: Time.current)
      add_tag(name: "1998")
      expect_refused(community)
      expect(Tag.count).to eq(0)
    end

    it "slows someone tagging faster than anyone writes" do
      sign_in(viewer)
      allow(Rails.cache).to receive(:increment).and_call_original
      allow(Rails.cache).to receive(:increment).with(a_string_including("tags"), any_args).and_return(Workspaces::Memories::TagsController::TAGS_AT_A_TIME + 1)

      add_tag(name: "1998")

      expect(response).to redirect_to(workspace_memory_tags_path(community, memory))
      expect(flash[:alert]).to eq(I18n.t("workspaces.memories.tags.create.rate_limited"))
      expect(Tag.count).to eq(0)
    end
  end

  describe "taking a tag off" do
    let!(:tagging) { memory.tag_with("1998", by: viewer) }

    it "lets whoever added it take it off, naming the word" do
      sign_in(viewer)

      delete workspace_memory_tag_path(community, memory, tagging)

      expect(response).to redirect_to(workspace_memory_tags_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.tags.destroy.removed", name: "1998"))
      expect(flash[:focus]).to eq("tags-on-memory")
      expect(memory.tags.reload).to be_empty
    end

    it "lets the memory's author take any tag off, and nobody else" do
      sign_in(member_in(community))
      delete workspace_memory_tag_path(community, memory, tagging)
      expect_refused(community)
      expect(memory.tags.reload).to be_present

      sign_in(author)
      delete workspace_memory_tag_path(community, memory, tagging)
      expect(memory.tags.reload).to be_empty
    end

    it "finds no tag through another memory" do
      sign_in(viewer)

      delete workspace_memory_tag_path(community, community_memory(community, author), tagging)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(memory.tags.reload).to be_present
    end

    it "keeps tags on in an archived community" do
      community.update!(archived_at: Time.current)
      sign_in(viewer)

      delete workspace_memory_tag_path(community, memory, tagging)

      expect_refused(community)
      expect(memory.tags.reload).to be_present
    end
  end

  describe "on the memory's own page" do
    it "shows the memory's tags, and a reflection's under that reflection" do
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
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(parsed_page.css("a[href='#{workspace_memory_tags_path(community, memory)}']")).to be_present

      sign_in(member_in(community, preset: "reader"))
      get workspace_memory_path(community, memory)
      expect(parsed_page.css("a[href='#{workspace_memory_tags_path(community, memory)}']")).to be_empty
    end
  end
end
