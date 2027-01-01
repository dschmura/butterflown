require "rails_helper"

RSpec.describe "Posting a memory", :photos, type: :request, community_members: true do
  def upload(bytes = jpeg_with_location, type: "image/jpeg", name: "pier.jpg")
    Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: name)
  end

  def form(words: "", visibility: "only_me", photo: {}, **memory)
    { memory: { visibility: visibility, person_ids: [ "" ], **memory,
                own_resources_attributes: { "0" => { kind: "written_reflection", words: words }, "1" => { kind: "photo", **photo } } } }
  end

  def page = response.parsed_body

  def latest = Memory.unscoped.order(:id).last

  def posted(community, author, body: "First words.", **attrs)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ], **attrs).tap(&:save!)
  end

  def refused(status: :found)
    expect(response).to have_http_status(status)
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  describe "the form" do
    it "starts private, and says so in the first choice" do
      community = lakeside
      sign_in(member_in(community))

      get new_workspace_memory_path(community)

      expect(response).to have_http_status(:ok)
      only_me = page.at_css("input[name='memory[visibility]'][value='only_me']")
      expect(only_me["checked"]).to be_present
      expect(page.at_css("##{only_me['aria-describedby']}").text).to eq(I18n.t("workspaces.memories.form.visibility.only_me_hint"))
    end

    it "offers posting anonymously only where the community allows it, with what it means" do
      allowing = lakeside
      closed = lakeside(anonymous_posting: false)
      author = member_in(allowing)
      create(:membership, workspace: closed, user: author)
      sign_in(author)

      get new_workspace_memory_path(allowing)
      expect(page.at_css("input[name='memory[anonymous]'][type='checkbox']")).to be_present
      expect(page.text).to include(I18n.t("workspaces.memories.form.anonymous_hint"), I18n.t("workspaces.memories.form.anonymous_promise"))
      get new_workspace_memory_path(closed)

      expect(page.at_css("input[name='memory[anonymous]']")).to be_nil
    end

    it "offers to share with every current member but the author and anyone they blocked, as the member list shows them" do
      community = lakeside
      author = member_in(community)
      friend = member_in(community)
      blocks_the_author = member_in(community)
      blocked = member_in(community, user: create(:user, first_name: "Zephyrine", last_name: "Quillfeather"))
      Block.create!(workspace: community, blocker: blocks_the_author, blocked: author)
      Block.create!(workspace: community, blocker: author, blocked: blocked)
      sign_in(author)

      get new_workspace_memory_path(community)

      people = page.css("input[name='memory[person_ids][]'][type='checkbox']").map { |box| box["value"].to_i }
      expect(people).to contain_exactly(friend.id, blocks_the_author.id)
      expect(response.body).not_to include("Zephyrine")
    end

    it "tells apart people with the same name by role and the year they joined" do
      community = lakeside
      author = member_in(community)
      twins = Array.new(2) { member_in(community, user: create(:user, first_name: "Sam", last_name: "Lee")) }
      sign_in(author)

      get new_workspace_memory_path(community)

      labels = page.css("input[name='memory[person_ids][]'][type='checkbox']").map { |box| box.parent.text.squish }
      year = twins.first.memberships.first.created_at.year
      expect(labels.grep(/Sam Lee/)).to all(eq("Sam Lee (Member, joined #{year})"))
    end

    it "isn't offered to anyone whose preset can't post" do
      community = lakeside
      [ member_in(community, preset: "reader"), member_in(community, preset: "participant"), member_in(community, :viewer) ].each do |person|
        sign_in(person)

        get new_workspace_memory_path(community)

        expect(response).to redirect_to(workspace_path(community))
        refused
      end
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

    it "keeps what the author wrote out of the log" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(words: "Something private.", content_warning: "Grief",
        photo: { photo: upload, alt_text: "Ana at the door", moment_attributes: { year: "1998" }, place: "Birch House" })

      logged = request.filtered_parameters["memory"]
      expect(logged["content_warning"]).to eq("[FILTERED]")
      expect(logged["own_resources_attributes"]["0"]["words"]).to eq("[FILTERED]")
      expect(logged["own_resources_attributes"]["1"].values_at("alt_text", "moment_attributes", "place")).to all(eq("[FILTERED]"))
    end

    it "saves a photo cleaned, with its alt text, caption, and details private unless shared" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(visibility: "community",
        photo: { photo: upload, alt_text: "The pier at dusk", body: "Last summer", moment_attributes: { year: "1998", part: "6" }, place: "The pier" })

      photo = latest.own_parts.sole
      expect(photo).to have_attributes(kind: "photo", alt_text: "The pier at dusk", body: "Last summer", taken_on: "1998-06", place: "The pier", share_details: false)
      expect(embedded_location?(photo.photo.download)).to be(false)
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.create.saved"))
    end

    # As a browser without script sends it: the empty place for a photo goes along.
    it "takes a photo and its date, and passes over a place for one left empty" do
      community = lakeside
      sign_in(member_in(community))
      empty = { kind: "photo", alt_text: "", body: "", place: "", share_details: "0", moment_attributes: { year: "", part: "", day: "", around: "0" } }
      sent = form(words: "Flat calm.", photo: { photo: upload, alt_text: "The pier", moment_attributes: { year: "1987", part: "winter", day: "", around: "1" } })
      sent[:memory][:own_resources_attributes]["2"] = empty

      post workspace_memories_path(community), params: sent

      expect(response).to redirect_to(workspace_memory_path(community, latest))
      expect(latest.own_parts.select(&:kind_photo?).map(&:taken_on)).to eq([ "1987-24~" ])
    end

    def refused_photo(reason)
      case reason
      when "over 100 megapixels" then [ png_declaring(10_000, 10_001), "image/png", "huge.png", :too_large ]
      when "not a picture" then [ "<html>not a photo</html>", "text/html", "page.html", :not_cleaned ]
      else [ "\xFF\xD8 broken".b, "image/jpeg", "broken.jpg", :not_cleaned ]
      end
    end

    [ "over 100 megapixels", "not a picture", "unreadable" ].each do |reason|
      it "keeps what was typed, stores nothing, and names the photo when it's #{reason}" do
        community = lakeside
        sign_in(member_in(community))
        bytes, type, name, error = refused_photo(reason)

        expect {
          post workspace_memories_path(community), params: form(words: "Keep these words.", content_warning: "Grief",
            photo: { photo: upload(bytes, type: type, name: name), alt_text: "A photo" })
        }.not_to change(ActiveStorage::Blob, :count)

        message = I18n.t("activerecord.errors.models.memory_resource.attributes.photo.#{error}")
        expect(response).to have_http_status(:unprocessable_content)
        expect(Memory.count).to eq(0)
        expect(page.at_css("lexxy-editor[name*='[words]']")["value"]).to include("Keep these words.")
        expect(page.at_css("input[value='A photo']")).to be_present
        expect(page.at_css("input[name='memory[content_warning]']")["value"]).to eq("Grief")
        file = page.at_css("input[type='file'][name*='[photo]']")
        expect(file["aria-invalid"]).to eq("true")
        expect(page.at_css("##{file['id']}-error").text).to eq(message)
        expect(page.at_css("[data-slot='error-summary'] a[href='##{file['id']}']").text)
          .to eq(I18n.t("workspaces.memories.form.photo_error", number: 1, message: message))
      end
    end

    it "keeps what was typed and stores nothing when a photo is over 20 MB" do
      community = lakeside
      sign_in(member_in(community))
      big = upload("\xFF\xD8".b + ("x" * 21.megabytes), name: "big.jpg")

      expect {
        post workspace_memories_path(community), params: form(words: "Keep these words.", photo: { photo: big, alt_text: "A big photo" })
      }.not_to change(ActiveStorage::Blob, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(page.at_css("lexxy-editor[name*='[words]']")["value"]).to include("Keep these words.")
      expect(page.text).to include("The photo is over 20 MB")
    end

    it "saves several photos at once, or none of them, naming each one that was refused" do
      community = lakeside
      sign_in(member_in(community))
      photos = lambda do |third|
        { "1" => { kind: "photo", photo: upload, alt_text: "The dock" },
          "2" => { kind: "photo", photo: upload(name: "boat.jpg"), alt_text: "The boat" },
          "3" => { kind: "photo", photo: third, alt_text: "The lake" } }
      end
      params = ->(third) { { memory: { visibility: "community", person_ids: [ "" ], own_resources_attributes: photos.call(third) } } }

      expect {
        post workspace_memories_path(community), params: params.call(upload(png_declaring(10_000, 10_001), type: "image/png", name: "huge.png"))
      }.not_to change(ActiveStorage::Blob, :count)
      expect(response).to have_http_status(:unprocessable_content)
      summary = page.css("[data-slot='error-summary'] a").map(&:text)
      expect(summary).to eq([ I18n.t("workspaces.memories.form.photo_error", number: 3,
        message: I18n.t("activerecord.errors.models.memory_resource.attributes.photo.too_large")) ])
      expect(page.css("[data-memory-form-target='photos'] input[name$='[alt_text]']").map { |input| input["value"] }).to eq([ "The dock", "The boat", "The lake" ])
      post workspace_memories_path(community), params: params.call(upload(name: "lake.jpg"))

      expect(latest.own_parts.map(&:alt_text)).to eq([ "The dock", "The boat", "The lake" ])
      expect(latest.own_parts).to all(be_ready_to_serve)
    end

    it "takes who may comment and who may reflect, and they hold" do
      community = lakeside
      author = member_in(community)
      other = member_in(community)
      sign_in(author)

      post workspace_memories_path(community), params: form(words: "Just for reading.", visibility: "community",
        comment_rule: "author", reflect_rule: "author")

      memory = latest
      expect(memory).to have_attributes(comment_rule: "author", reflect_rule: "author")
      Current.workspace = community
      expect(CommentPolicy.new(other, Comment.new(commentable: memory, author: other)).create?).to be(false)
      expect(ReflectionPolicy.new(other, MemoryResource.new(memory: memory, contributor: other, kind: "written_reflection")).create?).to be(false)
      expect(CommentPolicy.new(author, Comment.new(commentable: memory, author: author)).create?).to be(true)
    ensure
      Current.workspace = nil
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

    it "asks for a description of a photo it shares, linked to its field" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(visibility: "community", photo: { photo: upload })

      expect(response).to have_http_status(:unprocessable_content)
      link = page.at_css("[data-slot='error-summary'] a[href='#memory_own_resources_attributes_1_alt_text']")
      expect(link.text).to eq(I18n.t("workspaces.memories.form.photo_error", number: 1, message: "The photo's description can't be blank"))
      expect(page.at_css("#memory_own_resources_attributes_1_alt_text")).to be_present
    end

    it "asks for something to save" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form

      expect(response).to have_http_status(:unprocessable_content)
      expect(page.text).to include(I18n.t("activerecord.errors.models.memory.attributes.base.needs_a_resource"))
    end

    it "shares with the people chosen, and refuses someone the author blocked" do
      community = lakeside
      author = member_in(community)
      friend = member_in(community)
      blocked = member_in(community)
      Block.create!(workspace: community, blocker: author, blocked: blocked)
      sign_in(author)

      post workspace_memories_path(community), params: form(words: "For two.", visibility: "specific_people", person_ids: [ friend.id, blocked.id ])
      expect(response).to have_http_status(:unprocessable_content)
      expect(page.text).to include(I18n.t("activerecord.errors.models.memory_access.attributes.user.blocked_by_you"))
      post workspace_memories_path(community), params: form(words: "For two.", visibility: "specific_people", person_ids: [ friend.id ])

      expect(latest.person_ids).to eq([ friend.id ])
    end

    it "ignores what an author may not set" do
      community = lakeside(anonymous_posting: false)
      author = member_in(community)
      sign_in(author)

      post workspace_memories_path(community), params: form(words: "Trying things.", author_id: member_in(community).id,
        anonymous: "1", hidden_at: Time.current, discarded_at: Time.current, workspace_id: lakeside.id, kept_as_memory_id: 1,
        own_resources_attributes: { "0" => { kind: "written_reflection", words: "Trying things.", hidden_at: Time.current,
                                             kept_as_memory_id: 1, contributor_id: member_in(community).id } })

      expect(latest).to have_attributes(author: author, anonymous: false, discarded_at: nil, workspace: community)
      expect(latest.own_parts.sole).to have_attributes(hidden_at: nil, kept_as_memory_id: nil, contributor: author)
    end

    it "posts anonymously where the community allows it" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(words: "Unsigned.", visibility: "community", anonymous: "1")

      expect(latest.anonymous).to be(true)
    end

    it "refuses anyone whose preset can't post" do
      community = lakeside
      [ member_in(community, preset: "reader"), member_in(community, preset: "participant"), member_in(community, :viewer) ].each do |person|
        sign_in(person)

        expect { post workspace_memories_path(community), params: form(words: "No.") }.not_to change(Memory, :count)
        refused
      end
    end

    it "refuses everyone in an archived community, and keeps everyone out of a suspended one" do
      archived = lakeside
      suspended = lakeside
      owner = member_in(archived, :owner)
      create(:membership, :owner, workspace: suspended, user: owner)
      archived.update_columns(archived_at: Time.current)
      suspended.update_columns(suspended_at: Time.current)
      sign_in(owner)

      expect { post workspace_memories_path(archived), params: form(words: "No.") }.not_to change(Memory, :count)
      refused
      expect { post workspace_memories_path(suspended), params: form(words: "No.") }.not_to change(Memory, :count)
      expect(response).to redirect_to(workspaces_path)
      expect(flash[:alert]).to eq(I18n.t("workspaces.locked_notice"))
    end
  end

  describe "changing it" do
    it "lets its author change the words, share it, and add a photo" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author)
      words = memory.own_parts.first
      sign_in(author)

      get edit_workspace_memory_path(community, memory)
      expect(response).to have_http_status(:ok)
      patch workspace_memory_path(community, memory), params: { memory: { visibility: "community", person_ids: [ "" ],
        own_resources_attributes: { "0" => { id: words.id, words: "Better words." },
                                    "1" => { kind: "photo", photo: upload, alt_text: "The pier" } } } }

      expect(response).to redirect_to(workspace_memory_path(community, memory))
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.update.saved"))
      expect(memory.reload.visibility).to eq("community")
      expect(memory.own_parts.map { |part| part.body || part.alt_text }).to eq([ "Better words.", "The pier" ])
    end

    it "removes one of two parts" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author)
      photo = photo_on(memory, by: author)
      sign_in(author)

      patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: { "1" => { id: photo.id, _destroy: "1" } } } }

      expect(response).to redirect_to(workspace_memory_path(community, memory))
      expect(memory.reload.own_parts.map(&:kind)).to eq([ "written_reflection" ])
    end

    it "never changes a part's kind once it is saved" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author)
      words = memory.own_parts.first
      sign_in(author)

      patch workspace_memory_path(community, memory),
        params: { memory: { own_resources_attributes: { "0" => { id: words.id, kind: "photo", words: "Still words." } } } }

      expect(response).to redirect_to(workspace_memory_path(community, memory))
      expect(words.reload).to have_attributes(kind: "written_reflection", body: "Still words.")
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

    it "never reaches someone else's reflection on it, to change it or remove it" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")
      sign_in(author)

      patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: { "0" => { id: reflection.id, words: "Rewritten." } } } }
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: { "0" => { id: reflection.id, _destroy: "1" } } } }

      expect(response).to redirect_to(root_path)
      expect(reflection.reload.body).to eq("Theirs.")
    end

    %i[admin plain].each do |kind|
      describe "for someone else, a #{kind == :admin ? "community admin" : "member"}" do
        def other(community, kind) = kind == :admin ? member_in(community, :admin) : member_in(community)

        it "refuses the form" do
          community = lakeside
          memory = posted(community, member_in(community), visibility: "community")
          sign_in(other(community, kind))

          get edit_workspace_memory_path(community, memory)

          expect(response).to redirect_to(workspace_path(community))
          refused
        end

        it "refuses a change" do
          community = lakeside
          memory = posted(community, member_in(community), visibility: "community")
          sign_in(other(community, kind))

          patch workspace_memory_path(community, memory), params: { memory: { visibility: "only_me" } }

          refused
          expect(memory.reload.visibility).to eq("community")
        end

        it "refuses a delete" do
          community = lakeside
          memory = posted(community, member_in(community), visibility: "community")
          sign_in(other(community, kind))

          delete workspace_memory_path(community, memory)

          refused
          expect(memory.reload.discarded_at).to be_nil
        end
      end
    end

    it "lets the author change their own words and audience, and delete it, after their preset stops posting" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      words = memory.own_parts.first
      community.memberships.find_by!(user: author).update!(preset: "reader")
      sign_in(author)

      patch workspace_memory_path(community, memory), params: { memory: { visibility: "only_me",
        own_resources_attributes: { "0" => { id: words.id, words: "Still mine." } } } }
      expect(memory.reload).to have_attributes(visibility: "only_me")
      expect(words.reload.body).to eq("Still mine.")
      patch workspace_memory_path(community, memory), params: { memory: {
        own_resources_attributes: { "1" => { kind: "written_reflection", words: "A new part." } } } }
      refused
      expect(memory.own_parts.size).to eq(1)
      delete workspace_memory_path(community, memory)

      expect(memory.reload).to be_discarded
    end

    it "keeps an archived community's memories as they are, for their author too" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      community.update_columns(archived_at: Time.current)
      sign_in(author)

      patch workspace_memory_path(community, memory), params: { memory: { visibility: "only_me" } }
      refused
      delete workspace_memory_path(community, memory)

      refused
      expect(memory.reload).to have_attributes(visibility: "community", discarded_at: nil)
    end

    it "can't be changed while moderation holds it, says why, and can still be deleted" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      Flag.hide_directly!(memory, by: member_in(community, :admin), reason: "harassment")
      sign_in(author)

      get edit_workspace_memory_path(community, memory)
      expect(response).to redirect_to(workspace_memory_path(community, memory))
      expect(flash[:alert]).to eq(I18n.t("workspaces.memories.held"))
      patch workspace_memory_path(community, memory), params: { memory: { visibility: "only_me" } }
      expect(flash[:alert]).to eq(I18n.t("workspaces.memories.held"))
      expect(memory.reload.visibility).to eq("community")
      delete workspace_memory_path(community, memory)

      expect(memory.reload).to be_discarded
    end

    it "deletes on the author's word: gone from the feed now, purged after 90 days" do
      community = lakeside
      author = member_in(community)
      memory = posted(community, author, visibility: "community")
      sign_in(author)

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
