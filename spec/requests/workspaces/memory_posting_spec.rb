require "rails_helper"

RSpec.describe "Posting a memory", :photos, type: :request, community_members: true do
  def upload(bytes = jpeg_with_location, type: "image/jpeg", name: "pier.jpg")
    Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: name)
  end

  def form(words: "", visibility: "only_me", photo: {}, **memory)
    { memory: { visibility: visibility, person_ids: [ "" ], **memory,
                own_resources_attributes: { "0" => { kind: "written_reflection", body: words }, "1" => { kind: "photo", **photo } } } }
  end

  def page = Nokogiri::HTML(response.body)

  def latest = Memory.unscoped.order(:id).last

  describe "the form" do
    it "starts private, and says so" do
      community = lakeside
      sign_in(member_in(community))

      get new_workspace_memory_path(community)

      expect(response).to have_http_status(:ok)
      expect(page.at_css("input[name='memory[visibility]'][value='only_me']")["checked"]).to be_present
      expect(page.text).to include(I18n.t("workspaces.memories.form.visibility.only_me_hint"))
      expect(page.text).to include(I18n.t("workspaces.memories.form.private_by_default"))
    end

    it "offers posting anonymously only where the community allows it, with what it means" do
      allowing = lakeside
      closed = lakeside(anonymous_posting: false)
      author = member_in(allowing)
      create(:membership, workspace: closed, user: author)
      sign_in(author)

      get new_workspace_memory_path(allowing)
      expect(page.at_css("input[name='memory[anonymous]'][type='checkbox']")).to be_present
      expect(page.text).to include(I18n.t("workspaces.memories.form.anonymous_hint"))
      get new_workspace_memory_path(closed)

      expect(page.at_css("input[name='memory[anonymous]']")).to be_nil
    end

    it "offers to share only with members the author may name, never saying who is blocked" do
      community = lakeside
      author = member_in(community)
      friend = member_in(community, user: create(:user, first_name: "Odalys", last_name: "Brightwater"))
      blocked = member_in(community, user: create(:user, first_name: "Zephyrine", last_name: "Quillfeather"))
      Block.create!(workspace: community, blocker: blocked, blocked: author)
      sign_in(author)

      get new_workspace_memory_path(community)

      people = page.css("input[name='memory[person_ids][]'][type='checkbox']").map { |box| box["value"].to_i }
      expect(people).to contain_exactly(friend.id)
      expect(response.body).not_to include("Zephyrine")
      expect(page.text).not_to match(/block/i)
    end

    it "isn't offered to someone whose preset can't post" do
      community = lakeside
      sign_in(member_in(community, preset: "reader"))

      get new_workspace_memory_path(community)

      expect(response).to redirect_to(workspace_path(community))
      expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
    end
  end

  describe "saving" do
    it "saves words as a private draft by default, credited to its author" do
      community = lakeside
      author = member_in(community)
      sign_in(author)

      post workspace_memories_path(community), params: form(words: "The night the power went out.")

      memory = latest
      expect(response).to redirect_to(workspace_memory_path(community, memory))
      expect(memory).to have_attributes(author: author, visibility: "only_me", anonymous: false)
      expect(memory.own_parts.map(&:body)).to eq([ "The night the power went out." ])
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.create.saved_private"))
    end

    it "saves a photo cleaned, with its alt text, caption, and details private unless shared" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(visibility: "community",
        photo: { photo: upload, alt_text: "The pier at dusk", body: "Last summer", taken_on: "June 1998", place: "The pier" })

      photo = latest.own_parts.sole
      expect(photo).to have_attributes(kind: "photo", alt_text: "The pier at dusk", body: "Last summer", share_details: false)
      expect(embedded_location?(photo.photo.download)).to be(false)
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.create.saved"))
    end

    it "keeps what was typed and says plainly why a photo was refused" do
      community = lakeside
      sign_in(member_in(community))

      expect {
        post workspace_memories_path(community), params: form(words: "Keep these words.",
          photo: { photo: upload(png_declaring(10_000, 10_001), type: "image/png", name: "huge.png"), alt_text: "A huge photo" })
      }.not_to change(Memory, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(page.at_css("textarea[name*='[body]']").text).to include("Keep these words.")
      expect(page.at_css("input[value='A huge photo']")).to be_present
      expect(page.text).to include("100 megapixels")
      expect(page.text).to include(I18n.t("workspaces.memories.form.choose_photo_again"))
    end

    it "folds words and photo once under the one warning the author gave" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(words: "Hard to write.", visibility: "community", content_warning: "Grief",
        photo: { photo: upload, alt_text: "The empty chair" })
      follow_redirect!

      folds = page.css("[data-memory-body] details[data-content-warning]")
      expect(folds.size).to eq(1)
      expect(folds.first.text).to include("Hard to write.")
      expect(folds.first.at_css("img[alt='The empty chair']")).to be_present
    end

    it "asks for a description of a photo" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(photo: { photo: upload })

      expect(response).to have_http_status(:unprocessable_content)
      expect(page.text).to include("The photo's description can't be blank")
    end

    it "asks for something to save" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form

      expect(response).to have_http_status(:unprocessable_content)
      expect(page.text).to include(I18n.t("activerecord.errors.models.memory.attributes.base.needs_a_resource"))
    end

    it "shares with the people chosen, and refuses someone blocked with the words for a non-member" do
      community = lakeside
      author = member_in(community)
      friend = member_in(community)
      blocked = member_in(community)
      Block.create!(workspace: community, blocker: author, blocked: blocked)
      sign_in(author)

      post workspace_memories_path(community), params: form(words: "For two.", visibility: "specific_people", person_ids: [ friend.id, blocked.id ])
      expect(response).to have_http_status(:unprocessable_content)
      expect(page.text).to include(I18n.t("activerecord.errors.models.memory_access.attributes.user.not_a_member"))
      post workspace_memories_path(community), params: form(words: "For two.", visibility: "specific_people", person_ids: [ friend.id ])

      expect(latest.person_ids).to eq([ friend.id ])
    end

    it "ignores what an author may not set" do
      community = lakeside(anonymous_posting: false)
      author = member_in(community)
      sign_in(author)

      post workspace_memories_path(community), params: form(words: "Trying things.", author_id: member_in(community).id,
        anonymous: "1", hidden_at: Time.current, discarded_at: Time.current, workspace_id: lakeside.id)

      expect(latest).to have_attributes(author: author, anonymous: false, discarded_at: nil, workspace: community)
    end

    it "posts anonymously where the community allows it" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(words: "Unsigned.", visibility: "community", anonymous: "1")

      expect(latest.anonymous).to be(true)
    end

    it "refuses someone whose preset can't post" do
      community = lakeside
      sign_in(member_in(community, preset: "reader"))

      expect { post workspace_memories_path(community), params: form(words: "No.") }.not_to change(Memory, :count)
    end
  end

  describe "changing it" do
    def posted(community, author, **attrs)
      community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "First words." } ], **attrs).tap(&:save!)
    end

    it "lets its author change the words, share it, and add a photo" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author)
      words = memory.own_parts.first
      sign_in(author)

      get edit_workspace_memory_path(community, memory)
      expect(response).to have_http_status(:ok)
      patch workspace_memory_path(community, memory), params: { memory: { visibility: "community", person_ids: [ "" ],
        own_resources_attributes: { "0" => { id: words.id, body: "Better words." },
                                    "1" => { kind: "photo", photo: upload, alt_text: "The pier" } } } }

      expect(response).to redirect_to(workspace_memory_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.update.saved"))
      expect(memory.reload.visibility).to eq("community")
      expect(memory.own_parts.map { |part| part.body || part.alt_text }).to eq([ "Better words.", "The pier" ])
    end

    it "offers its author, and only its author, the way to change it from its page" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      change = "a[href='#{edit_workspace_memory_path(community, memory)}']"

      sign_in(author)
      get workspace_memory_path(community, memory)
      expect(page.at_css(change).text.squish).to eq(I18n.t("workspaces.memories.show.change"))
      sign_in(member_in(community, :admin))
      get workspace_memory_path(community, memory)

      expect(page.at_css(change)).to be_nil
    end

    it "never reaches someone else's reflection on it" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")
      sign_in(author)

      patch workspace_memory_path(community, memory), params: { memory: {
        own_resources_attributes: { "0" => { id: reflection.id, body: "Rewritten." } } } }

      expect(reflection.reload.body).to eq("Theirs.")
    end

    it "is the author's alone to change or delete" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      sign_in(member_in(community, :admin))

      get edit_workspace_memory_path(community, memory)
      expect(response).to have_http_status(:found)
      patch workspace_memory_path(community, memory), params: { memory: { visibility: "only_me" } }
      delete workspace_memory_path(community, memory)

      expect(memory.reload).to have_attributes(visibility: "community", discarded_at: nil)
    end

    it "deletes on the author's word: gone from the feed now, purged after 90 days" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      sign_in(author)

      get edit_workspace_memory_path(community, memory)
      expect(page.text).to include(I18n.t("workspaces.memories.edit.delete_warning"))
      delete workspace_memory_path(community, memory)

      expect(response).to redirect_to(workspace_path(community))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.destroy.deleted"))
      expect(memory.reload).to be_discarded
      expect(Memory.visible_to(author).exists?(memory.id)).to be(false)
    end
  end

  describe "the feed's prompt" do
    it "leads someone who can post to sharing a memory, and stays quiet for someone who can't" do
      community = lakeside
      sign_in(member_in(community))
      get workspace_path(community)
      expect(page.at_css("a[href='#{new_workspace_memory_path(community)}']")).to be_present

      sign_in(member_in(community, preset: "reader"))
      get workspace_path(community)
      expect(page.at_css("a[href='#{new_workspace_memory_path(community)}']")).to be_nil
    end
  end
end
