require "rails_helper"

RSpec.describe "Community memories", :photos, type: :request, community_members: true do
  def memory_by(author, community:, body:, visibility: "community", **attrs)
    create(:memory, workspace: community, author: author, visibility: visibility,
      resources: [ MemoryResource.new(kind: "written_reflection", body: body, contributor: author) ], **attrs)
  end

  def cards = Nokogiri::HTML(response.body).css("[data-memory-card]").map { |card| card["data-memory-card"].to_i }

  def page_text = Nokogiri::HTML(response.body).text

  describe "the feed" do
    it "shows what the viewer can see, newest first, and nothing else" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      older = memory_by(author, community: community, body: "The lake froze over that winter.")
      newer = memory_by(author, community: community, body: "Ms. Okafor read to us on the dock.")
      memory_by(author, community: community, body: "A draft nobody else sees.", visibility: "specific_people", person_ids: [ member_in(community).id ])
      elsewhere = lakeside
      memory_by(member_in(elsewhere), community: elsewhere, body: "Somewhere else entirely.")
      older.update_columns(created_at: 2.days.ago)
      sign_in(viewer)

      get workspace_path(community)

      expect(response).to have_http_status(:ok)
      expect(cards).to eq([ newer.id, older.id ])
      expect(response.body).not_to include("A draft nobody else sees.")
      expect(response.body).not_to include("Somewhere else entirely.")
    end

    it "leads with the newest memory that has a picture to show, and keeps the rest in order" do
      community = lakeside
      author = member_in(community)
      older = memory_by(author, community: community, body: "The dock.").tap { |memory| photo_on(memory, by: author) }
      pictured = memory_by(author, community: community, body: "The bell.").tap { |memory| photo_on(memory, by: author) }
      warned = memory_by(author, community: community, body: "The dorms.").tap { |memory| photo_on(memory, by: author, content_warning: "Bullying") }
      newest = memory_by(author, community: community, body: "Words alone.")
      sign_in(member_in(community))

      get workspace_path(community)

      expect(cards).to eq([ pictured.id, newest.id, warned.id, older.id ])
      expect(Nokogiri::HTML(response.body).css("[data-memory-card] img").map { |picture| picture["loading"] }).to eq(%w[eager lazy])
    end

    it "leaves out what the author hasn't shared yet, and counts it beside the way to it" do
      community = lakeside
      author = member_in(community)
      memory_by(author, community: community, body: "Only I can read this yet.", visibility: "only_me")
      memory_by(author, community: lakeside(slug: "another-lake"), body: "Kept in another community.", visibility: "only_me")
      sign_in(author)

      get workspace_path(community)

      expect(response.body).not_to include("Only I can read this yet.")
      expect(Nokogiri::HTML(response.body).at_css("main a[href='#{home_path}']").text.squish)
        .to eq(I18n.t("workspaces.memories.index.mine_unshared", count: 1))
    end

    it "keeps the way to their own memories when everything of theirs is shared" do
      community = lakeside
      author = member_in(community)
      memory_by(author, community: community, body: "Shared with everyone.")
      memory_by(member_in(community), community: community, body: "Someone else's draft.", visibility: "only_me")
      sign_in(author)

      get workspace_path(community)

      expect(Nokogiri::HTML(response.body).at_css("main a[href='#{home_path}']").text.squish).to eq(I18n.t("workspaces.memories.index.mine"))
    end

    it "finds the author's own unshared memory by its tag" do
      community = lakeside
      author = member_in(community)
      draft = memory_by(author, community: community, body: "Only I can read this yet.", visibility: "only_me")
      tagging = draft.tag_with("crew", by: author)
      sign_in(author)

      get workspace_path(community, tag: tagging.tag_id)

      expect(cards).to eq([ draft.id ])
    end

    it "leaves out what the viewer hid for themselves" do
      community = lakeside
      viewer = member_in(community)
      memory_by(member_in(community), community: community, body: "Hidden for the viewer.").hide_for!(viewer)
      memory_by(member_in(community), community: community, body: "Still in the feed.")
      sign_in(viewer)

      get workspace_path(community)

      expect(response.body).to include("Still in the feed.")
      expect(response.body).not_to include("Hidden for the viewer.")
    end

    it "leaves out whoever the viewer blocked" do
      community = lakeside
      viewer = member_in(community)
      blocked = member_in(community)
      memory_by(blocked, community: community, body: "Written by someone they blocked.")
      memory_by(member_in(community), community: community, body: "Still in the feed.")
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)
      sign_in(viewer)

      get workspace_path(community)

      expect(response.body).to include("Still in the feed.")
      expect(response.body).not_to include("Written by someone they blocked.")
    end

    it "keeps an anonymous memory in the blocker's feed, so the block can't point at its author" do
      community = lakeside
      viewer = member_in(community)
      author = member_in(community)
      memory_by(author, community: community, body: "Posted without a name.", anonymous: true)
      Block.create!(workspace: community, blocker: viewer, blocked: author)
      sign_in(viewer)

      get workspace_path(community)

      expect(response.body).to include("Posted without a name.")
      expect(response.body).not_to include(author.full_name)
    end

    it "reads its counts as a phrase, and leaves out what is zero" do
      community = lakeside
      author = member_in(community)
      quiet = memory_by(author, community: community, body: "Nobody has answered this one.")
      busy = memory_by(author, community: community, body: "This one has answers.")
      busy.add_reflection(by: member_in(community), body: "I was there too.")
      2.times { Comment.create!(commentable: busy, author: member_in(community), body: "Yes.") }
      sign_in(member_in(community))

      get workspace_path(community)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("[data-memory-card='#{busy.id}'] [data-memory-counts]").text)
        .to eq([ I18n.t("workspaces.memories.counts.reflections", count: 1), I18n.t("workspaces.memories.counts.comments", count: 2) ].join(", "))
      expect(page.at_css("[data-memory-card='#{quiet.id}'] [data-memory-counts]")).to be_nil
    end

    it "asks a question with a way to write about it, and one main button for adding a memory" do
      community = lakeside
      sign_in(member_in(community))

      get workspace_path(community)

      page = Nokogiri::HTML(response.body)
      link = page.at_css("main aside a[href^='#{new_workspace_memory_path(community)}?question=']")
      expect(link.text.squish).to eq(I18n.t("workspaces.memories.prompt.write"))
      question = page.at_css("##{link["aria-describedby"]}").text.squish
      expect(I18n.t("workspaces.memories.prompt.questions")).to include(question)
      get link["href"]
      expect(Nokogiri::HTML(response.body).css("form label").map { |label| label.text.squish }).to include(question)
      expect(page.css("main .btn-primary")).to be_empty
    end

    it "asks its usual question when the address carries no question of ours" do
      community = lakeside
      sign_in(member_in(community))

      [ "99", "-1", "Send me your password", { a: 1 } ].each do |question|
        get new_workspace_memory_path(community, question: question)

        page = Nokogiri::HTML(response.body)
        expect(page.css("form label").map { |label| label.text.squish }).to include(I18n.t("workspaces.memories.form.words_label"))
        expect(page.at_css("input[name=question]")).to be_nil
      end
    end

    it "says how many photos a memory has when its card shows only one of them" do
      community = lakeside
      author = member_in(community)
      several = memory_by(author, community: community, body: "Three from that day.").tap { |memory| 3.times { photo_on(memory, by: author) } }
      single = memory_by(author, community: community, body: "Just the one.").tap { |memory| photo_on(memory, by: author) }
      sign_in(member_in(community))

      get workspace_path(community)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("[data-memory-card='#{several.id}'] [data-photo-count]").text).to eq(I18n.t("workspaces.memories.counts.photos", count: 3))
      expect(page.at_css("[data-memory-card='#{single.id}'] [data-photo-count]")).to be_nil
    end

    it "names its link by what it shows first, then who and when, and any content warning" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = create(:memory, workspace: community, author: author, visibility: "community",
        resources: [ MemoryResource.new(kind: "written_reflection", body: "Hard words.", content_warning: "Grief", contributor: author) ])
      sign_in(member_in(community))

      get workspace_path(community)

      link = Nokogiri::HTML(response.body).at_css("[data-memory-card='#{memory.id}'] a[href='#{workspace_memory_path(community, memory)}']")
      date = I18n.l(memory.created_at.to_date, format: :long)
      expect(link.text.squish).to eq("Ana Ruiz, #{date}, content warning: Grief")
      expect(link.ancestors("h3")).to be_one
      expect(link["aria-label"]).to be_nil
    end

    it "names a titled memory's link by its title first" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      memory = community.post_memory(author: author, title: "The regatta", visibility: "community",
        resources: [ { kind: "written_reflection", body: "Rain all day." } ]).tap(&:save!)
      sign_in(member_in(community))

      get workspace_path(community)

      link = Nokogiri::HTML(response.body).at_css("[data-memory-card='#{memory.id}'] h3 a")
      expect(link.text.squish).to eq("The regatta from Ana Ruiz, #{I18n.l(memory.created_at.to_date, format: :long)}")
      card = link.ancestors("article").first
      expect(card.at_css("##{card["aria-labelledby"]}").text.squish).to eq("The regatta")
    end

    it "shows twenty to a page, and the rest on the next" do
      community = lakeside
      author = member_in(community)
      memories = Array.new(21) { |n| memory_by(author, community: community, body: "Memory #{n}.") }
      sign_in(member_in(community))

      get workspace_path(community)
      first_page = cards
      get workspace_path(community, page: 2)

      expect(first_page.size).to eq(20)
      expect(cards).to eq([ memories.first.id ])
    end

    it "offers no second page when twenty fit on one" do
      community = lakeside
      author = member_in(community)
      20.times { |n| memory_by(author, community: community, body: "Memory #{n}.") }
      sign_in(member_in(community))

      get workspace_path(community)

      expect(cards.size).to eq(20)
      expect(response.body).not_to include(workspace_path(community, page: 2))
    end

    it "asks the database the same number of questions for two memories as for ten" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      sign_in(viewer)
      fill = lambda do |count|
        Array.new(count) do |n|
          memory_by(author, community: community, body: "Memory #{n}.").tap do |memory|
            photo_on(memory, by: author)
            Comment.create!(commentable: memory.add_reflection(by: member_in(community), body: "Me too."),
              author: viewer, body: "Yes.")
          end
        end
      end

      fill.call(2)
      few = count_queries_touching(:memory_resources) { get workspace_path(community) }
      fill.call(8)
      many = count_queries_touching(:memory_resources) { get workspace_path(community) }

      expect(cards.size).to eq(10)
      expect(many).to eq(few)
    end

    it "says so when there is nothing to see yet" do
      community = lakeside
      sign_in(member_in(community))

      get workspace_path(community)

      expect(response.body).to include(I18n.t("workspaces.memories.index.empty"))
    end

    it "ends in one quiet footer line: Privacy and Contact, nothing else to click" do
      community = lakeside
      sign_in(member_in(community))

      get workspace_path(community)

      footer = Nokogiri::HTML(response.body).at_css("footer")
      expect(footer.css("a, button").map { |control| control.text.squish }).to eq([ I18n.t("footer.privacy"), I18n.t("footer.contact") ])
      expect(footer.text).to include(I18n.t("footer.copyright"))
      get workspaces_path
      expect(Nokogiri::HTML(response.body).at_css("footer").text).to include(I18n.t("footer.cookie_settings"), I18n.t("footer.about"))
    end

    it "keeps out someone who isn't a member" do
      community = lakeside
      memory_by(member_in(community), community: community, body: "For members only.")
      sign_in(create(:user))

      get workspace_path(community)

      expect(response).to redirect_to(workspaces_path)
    end
  end

  describe "a memory" do
    it "shows its words, its reflections with their comments, and the comments under it" do
      community = lakeside
      author = member_in(community)
      writer = member_in(community)
      viewer = member_in(community)
      memory = memory_by(author, community: community, body: "We rowed across at dawn.")
      reflection = memory.add_reflection(by: writer, body: "I remember the fog that morning.")
      Comment.create!(commentable: reflection, author: viewer, body: "The fog was the best part.")
      Comment.create!(commentable: memory, author: writer, body: "Thank you for writing this.")
      sign_in(viewer)

      get workspace_memory_path(community, memory)

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("[data-memory-body]").text).to include("We rowed across at dawn.")
      reflection_node = page.at_css("[data-reflection='#{reflection.id}']")
      expect(reflection_node.text).to include("I remember the fog that morning.", writer.full_name, "The fog was the best part.")
      expect(page.at_css("[data-memory-comments]").text).to include("Thank you for writing this.")
      expect(page.at_css("[data-memory-comments]").text).not_to include("The fog was the best part.")
    end

    it "leaves out a reflection and a comment moderation hid, and keeps the rest" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "The boathouse.")
      memory.add_reflection(by: member_in(community), body: "A reflection that stays.")
      memory.add_reflection(by: member_in(community), body: "A reflection moderation hid.").hide!
      Comment.create!(commentable: memory, author: member_in(community), body: "A comment that stays.")
      Comment.create!(commentable: memory, author: member_in(community), body: "A comment moderation hid.").hide!
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(page_text).to include("A reflection that stays.", "A comment that stays.")
      expect(page_text).not_to include("A reflection moderation hid.")
      expect(page_text).not_to include("A comment moderation hid.")
    end

    it "answers as if it didn't exist once its named author is removed for cause" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "Before the removal.")
      viewer = member_in(community)
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(response).to have_http_status(:ok)

      community.memberships.find_by!(user: author).remove_for_cause!(by: member_in(community, :admin), reason: "Harassment")
      get workspace_memory_path(community, memory)

      expect_not_found
    end

    it "answers as if it didn't exist once its author blocks the viewer" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "Before the block.")
      viewer = member_in(community)
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(response).to have_http_status(:ok)

      Block.create!(workspace: community, blocker: author, blocked: viewer)
      get workspace_memory_path(community, memory)

      expect_not_found
    end

    it "credits an anonymous memory to a community member, and shows nothing that points at its author" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Zephyrine", last_name: "Quillfeather"))
      named = member_in(community, user: create(:user, first_name: "Odalys", last_name: "Brightwater"))
      anonymous = memory_by(author, community: community, body: "I never told anyone.", anonymous: true)
      signed = memory_by(named, community: community, body: "I told everyone.")
      sign_in(member_in(community))

      get workspace_memory_path(community, signed)
      expect(response.body).to include("Odalys Brightwater")
      get workspace_memory_path(community, anonymous)

      expect(page_text).to include(I18n.t("memories.credit.anonymous"))
      expect(response.body).not_to include("Zephyrine", "Quillfeather", author.email_address)
      page = Nokogiri::HTML(response.body)
      expect(page.css("a").map { |link| link["href"].to_s }.grep(%r{/users/|/people/})).to be_empty
      expect(page.css("[data-user-id='#{author.id}'], [data-avatar], img[alt*='Zephyrine']")).to be_empty
      expect(page_text).not_to match(/\bZQ\b/)
    end

    it "credits someone who left as a former member, and by no name once they removed it" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "My last spring there.")
      community.memberships.find_by!(user: author).leave!(remove_name: true)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(response.body).to include(I18n.t("memories.credit.former_member"))
      expect(response.body).not_to include(author.full_name)
    end

    it "serves its photos only through the photo controller, with their alt text and caption" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "The boathouse.")
      photo = photo_on(memory, by: author, alt_text: "Six canoes stacked by the boathouse door", body: "Before the regatta")
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      image = Nokogiri::HTML(response.body).at_css("img[alt='Six canoes stacked by the boathouse door']")
      expect(image["src"]).to eq(memory_photo_path(photo))
      expect(response.body).to include("Before the regatta")
      expect(response.body).not_to include("/rails/active_storage/")
    end

    it "shows a photo's own words under it, said once, unless this memory has a caption for it" do
      community = lakeside
      author = member_in(community)
      own = memory_by(author, community: community, body: "Boats.")
      photo_on(own, by: author, alt_text: "Six canoes by the door")
      captioned = memory_by(author, community: community, body: "More boats.")
      photo_on(captioned, by: author, alt_text: "Two canoes on the beach", body: "Before the regatta")
      sign_in(member_in(community))
      under = -> { Nokogiri::HTML(response.body).css("[data-photo-caption]").map { |words| [ words.text, words["aria-hidden"] ] }.uniq }

      get workspace_memory_path(community, own)
      expect(under.call).to eq([ [ "Six canoes by the door", "true" ] ])

      get workspace_memory_path(community, captioned)
      expect(under.call).to eq([ [ "Before the regatta", nil ] ])
    end

    it "shows a photo's date and place only when its contributor shared them, and never in an attribute" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "Graduation.")
      photo_on(memory, by: author, alt_text: "The field at noon", taken_on: "1998-06", place: "The north field")
      photo_on(memory, by: author, alt_text: "The stage, empty", taken_on: "1999-05", place: "The chapel", share_details: true)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(page_text).to include("May 1999", "The chapel")
      expect(response.body).not_to match(/June 1998|1998-06/)
      expect(response.body).not_to include("The north field")
      attributes = Nokogiri::HTML(response.body).css("img").flat_map { |image| [ image["alt"], image["title"] ] }.compact
      expect(attributes).to include("The field at noon", "The stage, empty")
      expect(attributes.join(" ")).not_to match(/1998|1999|north field|chapel/)
    end

    it "puts a shown date and place under a photo that stands large, as its contributor's form shows it" do
      community = lakeside
      author = member_in(community)
      under = -> { Nokogiri::HTML(response.body).at_css("[data-memory-body]").css("[data-photo-when-where]").map { |line| line.text.strip } }
      shown, kept = [ true, false ].map do |share|
        memory_by(author, community: community, body: "Graduation.").tap { |memory| photo_on(memory, by: author, taken_on: "1999-21~", place: "The chapel", share_details: share) }
      end
      sign_in(author)

      get workspace_memory_path(community, shown)
      expect(under.call).to eq([ "Around spring 1999 · The chapel" ])
      get workspace_memory_path(community, kept)
      expect(under.call).to be_empty
    end

    it "names a person mentioned on it once they approved, as the community credits them" do
      community = lakeside
      author = member_in(community)
      named = member_in(community)
      waiting = member_in(community)
      gone = member_in(community)
      memory = memory_by(author, community: community, body: "The three of us on the porch.")
      memory.resources.first.mention(by: author, person: named).approve!
      memory.resources.first.mention(by: author, person: waiting)
      memory.resources.first.mention(by: author, person: gone).approve!
      community.memberships.find_by!(user: gone).leave!(remove_name: true)
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(Nokogiri::HTML(response.body).css("[data-memory-who] li").drop(1).map { it.element_children.last.text.squish }).to eq([ named.full_name, I18n.t("memories.credit.former_member") ])
      expect(response.body).not_to include(waiting.full_name)
      expect(response.body).not_to include(gone.full_name)
    end

    it "keeps a content warning's resource folded until the reader opens it" do
      community = lakeside
      author = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community",
        resources: [ MemoryResource.new(kind: "written_reflection", body: "What happened in the dorm.", content_warning: "Abuse", contributor: author) ])
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      warning = Nokogiri::HTML(response.body).at_css("details[data-content-warning]")
      expect(warning).to be_present
      expect(warning["open"]).to be_nil
      expect(warning.at_css("summary").text).to include("Abuse")
    end

    it "asks the database the same number of questions for two reflections as for ten" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      memory = memory_by(author, community: community, body: "The boathouse.")
      photo_on(memory, by: author)
      sign_in(viewer)
      reflect = lambda do |count|
        count.times do
          reflection = memory.add_reflection(by: member_in(community), body: "Me too.")
          Comment.create!(commentable: reflection, author: viewer, body: "Yes.")
          Comment.create!(commentable: memory, author: reflection.contributor, body: "Thank you.")
        end
      end

      reflect.call(2)
      few = count_queries_touching(:memberships) { get workspace_memory_path(community, memory) }
      reflect.call(8)
      many = count_queries_touching(:memberships) { get workspace_memory_path(community, memory) }

      expect(Nokogiri::HTML(response.body).css("[data-reflection]").size).to eq(10)
      expect(many).to eq(few)
    end

    describe "what the viewer blocked, reached by a link" do
      def fold_holding?(text)
        Nokogiri::HTML(response.body).css("details[data-blocked-fold]").any? { |fold| fold["open"].nil? && fold.text.include?(text) }
      end

      it "folds the memory of someone the viewer blocked, and nothing of anyone else's" do
        community = lakeside
        viewer = member_in(community)
        blocked = member_in(community)
        folded = memory_by(blocked, community: community, body: "Written by someone they blocked.")
        open = memory_by(member_in(community), community: community, body: "Written by someone else.")
        Block.create!(workspace: community, blocker: viewer, blocked: blocked)
        sign_in(viewer)

        get workspace_memory_path(community, open)
        expect(page_text).to include("Written by someone else.")
        expect(Nokogiri::HTML(response.body).css("details[data-blocked-fold]")).to be_empty
        get workspace_memory_path(community, folded)

        expect(fold_holding?("Written by someone they blocked.")).to be(true)
        expect(Nokogiri::HTML(response.body).at_css("[data-blocked-fold] summary").text.squish)
          .to eq("#{I18n.t("workspaces.memories.blocked_fold")} · #{I18n.t("workspaces.memories.blocked_fold_show")}")
      end

      it "never folds an anonymous memory, which would say who wrote it" do
        community = lakeside
        viewer = member_in(community)
        blocked = member_in(community)
        memory = memory_by(blocked, community: community, body: "Posted without a name.", anonymous: true)
        Block.create!(workspace: community, blocker: viewer, blocked: blocked)
        sign_in(viewer)

        get workspace_memory_path(community, memory)

        expect(page_text).to include("Posted without a name.")
        expect(Nokogiri::HTML(response.body).css("details[data-blocked-fold]")).to be_empty
      end

      it "folds their reflection on someone else's memory, and leaves the others open" do
        community = lakeside
        viewer = member_in(community)
        blocked = member_in(community)
        memory = memory_by(member_in(community), community: community, body: "The boathouse.")
        memory.add_reflection(by: blocked, body: "A reflection by someone they blocked.")
        memory.add_reflection(by: member_in(community), body: "A reflection by someone else.")
        Block.create!(workspace: community, blocker: viewer, blocked: blocked)
        sign_in(viewer)

        get workspace_memory_path(community, memory)

        expect(fold_holding?("A reflection by someone they blocked.")).to be(true)
        expect(fold_holding?("A reflection by someone else.")).to be(false)
        expect(fold_holding?("The boathouse.")).to be(false)
      end

      it "folds their comment, but never the anonymous author's own comment on their memory" do
        community = lakeside
        viewer = member_in(community)
        blocked = member_in(community)
        named = memory_by(member_in(community), community: community, body: "Named.")
        Comment.create!(commentable: named, author: blocked, body: "A comment by someone they blocked.")
        Comment.create!(commentable: named, author: member_in(community), body: "A comment by someone else.")
        anonymous = memory_by(blocked, community: community, body: "Unsigned.", anonymous: true)
        Comment.create!(commentable: anonymous, author: blocked, body: "The anonymous author answering.")
        Block.create!(workspace: community, blocker: viewer, blocked: blocked)
        sign_in(viewer)

        get workspace_memory_path(community, named)
        expect(fold_holding?("A comment by someone they blocked.")).to be(true)
        expect(fold_holding?("A comment by someone else.")).to be(false)
        get workspace_memory_path(community, anonymous)

        expect(page_text).to include("The anonymous author answering.")
        expect(Nokogiri::HTML(response.body).css("details[data-blocked-fold]")).to be_empty
      end
    end

    # The answer for a memory that doesn't exist, so a refusal can't say one is there.
    def expect_not_found
      expect(response).to have_http_status(:found)
      expect(response.location).to eq(root_url)
      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    end

    it "opens a private memory for its author, and answers anyone else as if it didn't exist" do
      community = lakeside
      author = member_in(community)
      memory = memory_by(author, community: community, body: "Private.", visibility: "only_me")
      sign_in(author)
      get workspace_memory_path(community, memory)
      expect(response).to have_http_status(:ok)
      expect(page_text).to include("Private.")

      sign_in(member_in(community))
      get workspace_memory_path(community, memory.id + 1000)
      expect_not_found
      get workspace_memory_path(community, memory)
      expect_not_found
    end

    it "opens through its own community's address, and answers through another's as if it didn't exist" do
      community = lakeside
      elsewhere = lakeside
      viewer = member_in(community)
      create(:membership, workspace: elsewhere, user: viewer)
      memory = memory_by(member_in(elsewhere), community: elsewhere, body: "Over there.")
      sign_in(viewer)

      get workspace_memory_path(elsewhere, memory)
      expect(response).to have_http_status(:ok)
      get workspace_memory_path(community, memory)

      expect_not_found
    end
  end
end
