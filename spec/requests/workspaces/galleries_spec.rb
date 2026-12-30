require "rails_helper"

# A community's photos together, each under the memory it is on, inside what the viewer can see.
# /docs/developer/browsing
RSpec.describe "A community's gallery", :photos, type: :request, community_members: true, taking_part: true do
  # The photos the page shows, by description, under each memory's id.
  def photos_shown(community, **params)
    get workspace_gallery_path(community, **params)
    parsed_page.css("[data-gallery-memory]").to_h { |group| [ group["data-gallery-memory"].to_i, group.css("li img").map { it["alt"] } ] }
  end

  it "shows each memory's photos together, the newest memory first, and none for a memory without any" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    dawn = memory_with("Two canoes at dawn", "The far shore", community: community, author: author)
    community_memory(community, author)
    play = memory_with("The cast, bowing", community: community, author: author)
    sign_in(member_in(community))

    expect(photos_shown(community).to_a).to eq([ [ play.id, [ "The cast, bowing" ] ], [ dawn.id, [ "Two canoes at dawn", "The far shore" ] ] ])
    first = parsed_page.at_css("[data-gallery-memory='#{dawn.id}']")
    expect(first.css("li a").map { it["href"] }.uniq).to eq([ workspace_memory_path(community, dawn) ])
    expect(first.at_css("li img")["src"]).to eq(memory_photo_path(photo_described(dawn, "Two canoes at dawn"), size: "small"))
    expect(first.at_css("h2").text.squish).to start_with(I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
  end

  it "names a memory by its title, with when and where" do
    community = lakeside
    author = member_in(community)
    memory = carnival(community, author)
    photo_on(memory, by: author)
    sign_in(member_in(community))

    photos_shown(community)

    group = parsed_page.at_css("[data-gallery-memory='#{memory.id}']")
    expect(group.at_css("h2").text.squish).to eq("Winter Carnival")
    expect(group.at_css("h2 a")["href"]).to eq(workspace_memory_path(community, memory))
    expect(group.text).to include("1987", "The pond")
    expect(group.text).not_to include(I18n.l(Date.current, format: :long))
  end

  it "tells a memory with no title from its author's others, in its link, by the day it was added" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory_with("The dock", community: community, author: author)
    sign_in(member_in(community))

    photos_shown(community)

    expect(parsed_page.at_css("[data-gallery-memory] h2 a").text.squish).to eq("A memory from Ana Ruiz, #{I18n.l(Date.current, format: :long)}")
  end

  it "puts the cover first, then the order its author gave" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    photo_on(memory, by: author, alt_text: "Third", position: 2)
    photo_on(memory, by: author, alt_text: "Second", position: 1)
    photo_on(memory, by: author, alt_text: "Cover", cover: true)
    sign_in(member_in(community))

    expect(photos_shown(community)[memory.id]).to eq(%w[Cover Second Third])
  end

  it "shows six of a memory's photos at most, and says how many there are" do
    community = lakeside
    author = member_in(community)
    memory = memory_with(*(1..8).map { "Photo #{it}" }, community: community, author: author)
    sign_in(member_in(community))

    expect(photos_shown(community)[memory.id]).to eq((1..6).map { "Photo #{it}" })
    expect(parsed_page.at_css("[data-gallery-memory='#{memory.id}']").text).to include(I18n.t("workspaces.galleries.show.all_items", count: 8))
  end

  it "gives one or two pictures part of a row, in columns as wide, and more than two a row of their own" do
    community = lakeside
    author = member_in(community)
    one, two, three = (1..3).map { |count| memory_with(*(1..count).map { "Photo #{it}" }, community: community, author: author) }
    sign_in(member_in(community))

    photos_shown(community)

    spans = [ one, two, three ].map { parsed_page.at_css("[data-gallery-memory='#{it.id}']")["data-gallery-columns"] }
    expect(spans).to eq(%w[1 2 3])
  end

  it "includes photos on a reflection, except from someone the viewer blocked" do
    community = lakeside
    author, writer, viewer = Array.new(3) { member_in(community) }
    memory = memory_with("The dock", community: community, author: author)
    memory.add_reflection(by: writer, body: "I remember.")
    photo_on(memory, by: writer, alt_text: "The boathouse")
    sign_in(viewer)
    expect(photos_shown(community)[memory.id]).to eq([ "The dock", "The boathouse" ])

    Block.create!(workspace: community, blocker: viewer, blocked: writer)

    expect(photos_shown(community)[memory.id]).to eq([ "The dock" ])
  end

  it "takes a reflection's photos and files away with it, hidden by an admin or by the viewer" do
    community = lakeside
    author, writer, viewer = Array.new(3) { member_in(community) }
    memory = memory_with("The dock", community: community, author: author)
    reflection = memory.add_reflection(by: writer, body: "I remember.")
    photo_on(memory, by: writer, alt_text: "The boathouse")
    sign_in(viewer)
    expect(photos_shown(community)[memory.id]).to eq([ "The dock", "The boathouse" ])

    reflection.hide_for!(viewer)
    expect(photos_shown(community)[memory.id]).to eq([ "The dock" ])

    reflection.show_again_to!(viewer)
    expect(photos_shown(community)[memory.id]).to eq([ "The dock", "The boathouse" ])

    reflection.hide!
    expect(photos_shown(community)[memory.id]).to eq([ "The dock" ])
  end

  it "leaves out what the viewer can't see, hid, or whose author they blocked" do
    community = lakeside
    author, blocked, viewer = Array.new(3) { member_in(community) }
    shown = memory_with("Shown", "Hidden from me", community: community, author: author)
    photo_described(shown, "Hidden from me").hide_for!(viewer)
    memory_with("Private", community: community, author: author).update!(visibility: "only_me")
    memory_with("Blocked", community: community, author: blocked)
    memory_with("Elsewhere", community: lakeside(name: "Harbor Camp").tap { |camp| create(:membership, workspace: camp, user: author) }, author: author)
    Block.create!(workspace: community, blocker: viewer, blocked: blocked)
    sign_in(viewer)

    expect(photos_shown(community)).to eq(shown.id => [ "Shown" ])
  end

  it "keeps an anonymous author unnamed, and their memory in place for someone who blocked them" do
    community = lakeside
    author = person_in(community, "Ben", "Okafor")
    viewer = member_in(community)
    memory = community_memory(community, author, anonymous: true)
    photo_on(memory, by: author, alt_text: "The gate", filename: "ben-okafor.jpg")
    Block.create!(workspace: community, blocker: viewer, blocked: author)
    sign_in(viewer)

    expect(photos_shown(community)).to eq(memory.id => [ "The gate" ])
    expect(parsed_page.at_css("[data-gallery-memory]").to_html).not_to match(/okafor/i)
  end

  it "shows no photo behind a content warning, its own or one its writer gave beside it" do
    community = lakeside
    author, writer = Array.new(2) { member_in(community) }
    memory_with("Warned words", community: community, author: author).resources.first.update!(content_warning: "Illness")
    mixed = memory_with("In the open", "Warned photo", community: community, author: author)
    photo_described(mixed, "Warned photo").update!(content_warning: "Blood")
    open = memory_with("The dock", community: community, author: author)
    open.add_reflection(by: writer, body: "I remember.").update!(content_warning: "Grief")
    photo_on(open, by: writer, alt_text: "Beside the warned reflection")
    sign_in(member_in(community))

    expect(photos_shown(community).values.flatten).to eq([ "The dock" ])
  end

  it "says when there is nothing to show" do
    community = lakeside
    sign_in(member_in(community))

    expect(photos_shown(community)).to eq({})
    expect(parsed_page.text).to include(I18n.t("workspaces.galleries.show.empty"))
  end

  it "is found from the bar, the tabs and Browse, by guests too" do
    community = lakeside
    sign_in(member_in(community, :viewer))

    get workspace_path(community)
    expect(parsed_page.css("[data-community-nav] a, [data-community-tabs] a").count { it["href"] == workspace_gallery_path(community) }).to eq(2)
    get workspace_browse_path(community)
    expect(parsed_page.css("main a[href='#{workspace_gallery_path(community)}']").size).to eq(1)
    expect(get(workspace_gallery_path(community)).then { response.status }).to eq(200)
  end

  it "is closed to anyone outside the community" do
    community = lakeside
    sign_in(create(:user))

    get workspace_gallery_path(community)

    expect(response).not_to have_http_status(:ok)
  end

  it "asks the database the same number of questions for many memories as for one" do
    community = lakeside
    author = member_in(community)
    memory_with("One", "Two", community: community, author: author)
    sign_in(member_in(community))
    selects_for(workspace_gallery_path(community))
    few = selects_for(workspace_gallery_path(community))
    3.times { memory_with("Three", "Four", "Five", community: community, author: author) }

    expect(selects_for(workspace_gallery_path(community))).to eq(few)
  end

  describe "files in the words" do
    # Its files made ready once the words hold them, as their job leaves them, without the job.
    def words_holding(community, author, *files)
      memory_with_words(community, author, words_with(*files)).tap { files.each { |file| file.reload.update_columns(state: "ready") } }
    end

    def file_of(community, author, kind, **attrs) = create(:stored_file, uploader: author, workspace: community, kind: kind, **attrs)

    # As they are seen, without the words only a screen reader gets.
    def tiles(community)
      get workspace_gallery_path(community)
      shown = parsed_page.tap { |page| page.css(".sr-only").each(&:remove) }
      shown.css("[data-gallery-memory] li").map { it.text.squish.presence || it.at_css("img")["alt"] }
    end

    it "shows a picture, a video, sound and a PDF, in that order after the photos, by what they are and say" do
      community = lakeside
      author = member_in(community)
      picture = file_of(community, author, "image", description: "The old gate")
      video = file_of(community, author, "video", details: { "duration" => 192 })
      sound = file_of(community, author, "audio", details: { "duration" => 65 }, description: "The bus singalong")
      paper = file_of(community, author, "pdf")
      memory = words_holding(community, author, picture, video, sound, paper)
      photo_on(memory, by: author, alt_text: "The dock")
      sign_in(member_in(community))

      expect(tiles(community)).to eq([ "The dock", "The old gate", "Video, 3:12", "Sound, 1:05 The bus singalong", "PDF" ])
    end

    it "draws what a file is where it has no picture" do
      community = lakeside
      author = member_in(community)
      video = file_of(community, author, "video")
      words_holding(community, author, video, file_of(community, author, "audio"), file_of(community, author, "pdf"))
      sign_in(member_in(community))
      get workspace_gallery_path(community)
      expect(parsed_page.css("[data-gallery-memory] li svg[aria-hidden='true']").map(&:inner_html).uniq.size).to eq(3)

      create(:stored_file, parent: video.reload, kind: "image", slot: "poster", state: "ready", uploader: author)
      get workspace_gallery_path(community)

      expect(parsed_page.css("[data-gallery-memory] li svg[aria-hidden='true']").size).to eq(2)
    end

    it "shows a video's still, and no still as a picture of its own" do
      community = lakeside
      author = member_in(community)
      video = file_of(community, author, "video")
      words_holding(community, author, video)
      still = create(:stored_file, parent: video.reload, kind: "image", slot: "poster", state: "ready", uploader: author)
      sign_in(member_in(community))

      expect(tiles(community)).to eq([ "Video" ])
      drawn = parsed_page.css("[data-gallery-memory] li img").sole["src"]
      expect(StoredFile.find_signed(drawn[%r{files/([^/?]+)}, 1], purpose: :stored_file)).to eq(still)
    end

    it "says which memory one is in when nothing else tells it from the next" do
      community = lakeside
      author = person_in(community, "Ana", "Ruiz")
      words_holding(community, author, file_of(community, author, "pdf"), file_of(community, author, "pdf", description: "The Kestrel"))
      sign_in(member_in(community))
      get workspace_gallery_path(community)

      names = parsed_page.css("[data-gallery-memory] li a").map { it.text.squish }
      expect(names.first).to start_with("PDF").and include("A memory from Ana Ruiz")
      expect(names.last).to eq("PDF The Kestrel")
    end

    it "leaves out one still being prepared, one behind a warning, and a blocked person's" do
      community = lakeside
      author, blocked, viewer = Array.new(3) { member_in(community) }
      words_holding(community, author, file_of(community, author, "pdf")).resources.sole.update!(content_warning: "Illness")
      waiting = file_of(community, author, "pdf")
      words_holding(community, author, waiting)
      waiting.update_columns(state: "processing")
      open = community_memory(community, author)
      sound = file_of(community, blocked, "audio")
      open.resources.create!(contributor: blocked, kind: "written_reflection", words: words_with(sound))
      sound.reload.update_columns(state: "ready")
      sign_in(viewer)
      expect(tiles(community)).to eq([ "Sound" ])

      Block.create!(workspace: community, blocker: viewer, blocked: blocked)

      expect(tiles(community)).to eq([])
    end

    it "asks the database the same number of questions for many files as for one" do
      community = lakeside
      author = member_in(community)
      words_holding(community, author, file_of(community, author, "video"))
      sign_in(member_in(community))
      selects_for(workspace_gallery_path(community))
      few = selects_for(workspace_gallery_path(community))
      3.times { words_holding(community, author, file_of(community, author, "video"), file_of(community, author, "pdf")) }

      expect(selects_for(workspace_gallery_path(community))).to eq(few)
    end
  end

  describe "filtered" do
    it "shows only photos of memories with every tag asked for, and says which, each with a way off" do
      community = lakeside
      author = member_in(community)
      both, one = Array.new(2) { memory_with("A photo", community: community, author: author) }
      [ both, one ].each { it.tag_with("1998", by: author) }
      both.tag_with("Regatta", by: author)
      year, regatta = tag_named(community, "1998").id, tag_named(community, "Regatta").id
      sign_in(member_in(community))

      expect(photos_shown(community, tag: [ year ]).keys).to eq([ one.id, both.id ])
      expect(photos_shown(community, tag: [ year, regatta ]).keys).to eq([ both.id ])
      expect(parsed_page.at_css("title").text).to include("tagged 1998 and tagged Regatta", "Lakeside School")
      ways_off = parsed_page.css("[data-gallery-chosen] a").map { it["href"] }
      expect(ways_off).to eq([ workspace_gallery_path(community, tag: [ regatta ]), workspace_gallery_path(community, tag: [ year ]), workspace_gallery_path(community) ])
      expect(parsed_page.css("[data-gallery-filters] input[type='checkbox'][checked]").map { it["value"].to_i }).to contain_exactly(year, regatta)
    end

    it "shows a person's memories and those naming them, never one they shared anonymously" do
      community = lakeside
      ana, ben = person_in(community, "Ana", "Ruiz"), person_in(community, "Ben", "Okafor")
      hers = memory_with("By her", community: community, author: ana)
      memory_with("By him", community: community, author: ben)
      photo_on(community_memory(community, ana, anonymous: true), by: ana, alt_text: "By nobody")
      sign_in(member_in(community))

      expect(photos_shown(community, person: membership_of(ana, community).id)).to eq(hers.id => [ "By her" ])
      expect(parsed_page.at_css("[data-gallery-chosen]").text).to include("Ana Ruiz")
    end

    it "reads the same across a block as for someone with no photos" do
      community = lakeside
      ana, viewer = person_in(community, "Ana", "Ruiz"), member_in(community)
      memory_with("By her", community: community, author: ana)
      Block.create!(workspace: community, blocker: ana, blocked: viewer)
      sign_in(viewer)

      expect(photos_shown(community, person: membership_of(ana, community).id)).to eq({})
      expect(parsed_page.text).to include(I18n.t("workspaces.galleries.show.none_match"))
      expect(parsed_page.at_css("title").text).to start_with("Nothing matches")
    end

    it "answers a tag they don't know and a person who isn't here as not found" do
      community = lakeside
      author = member_in(community)
      memory_with("Mine", community: community, author: author).tap { it.tag_with("Secret", by: author) }.update!(visibility: "only_me")
      elsewhere = lakeside(name: "Harbor Camp")
      stranger = membership_of(member_in(elsewhere), elsewhere)
      sign_in(member_in(community))

      answers = [ { tag: tag_named(community, "Secret").id }, { tag: 0 }, { person: stranger.id }, { person: 0 } ].map do |asked|
        get workspace_gallery_path(community, **asked)
        [ response.status, flash[:alert] ]
      end

      expect(answers.uniq).to eq([ [ 302, I18n.t("errors.not_found") ] ])
    end

    it "shows the memories of a year, or of years open at either end, and says which" do
      community = lakeside
      author = member_in(community)
      eighties, nineties, undated = { "1987-02-14" => "Skaters", "1995~" => "Canoes", nil => "Dinner" }.map do |happened, alt_text|
        memory_with(alt_text, community: community, author: author).tap { |memory| memory.update!(happened: happened) }
      end
      sign_in(member_in(community))

      expect(photos_shown(community, from: "1987", to: "1987").keys).to eq([ eighties.id ])
      expect(parsed_page.at_css("title").text).to include("memories in 1987 –")
      expect(photos_shown(community, from: "1995", to: "1987").keys).to eq([ nineties.id, eighties.id ])
      expect(parsed_page.at_css("[data-gallery-chosen] li").text).to include("from 1987 to 1995")
      expect(parsed_page.at_css("[data-gallery-chosen] a")["href"]).to eq(workspace_gallery_path(community))
      expect(photos_shown(community, from: "1988").keys).to eq([ nineties.id ])
      expect(photos_shown(community, to: "1988", from: "").keys).to eq([ eighties.id ])
      expect(photos_shown(community, from: "1980s", to: [ "1987" ]).keys).to eq([ undated.id, nineties.id, eighties.id ])
      expect(parsed_page.css("select[name='from'] option").map { it["value"] }).to eq([ "", "1987", "1995" ])
    end

    it "keeps the other filters when one is taken off, and a year chosen that no memory has" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      memory = memory_with("Skaters", community: community, author: ana)
      memory.update!(happened: "1987")
      memory.tag_with("Regatta", by: ana)
      tag, person = tag_named(community, "Regatta").id, membership_of(ana, community).id
      sign_in(member_in(community))

      expect(photos_shown(community, tag: [ tag ], person: person, to: "1990").keys).to eq([ memory.id ])

      ways_off = parsed_page.css("[data-gallery-chosen] li").to_h { [ it.at_css("a").children.first.text.strip, it.at_css("a")["href"] ] }
      expect(ways_off).to include(
        "tagged Regatta" => workspace_gallery_path(community, tag: [], person: person, to: 1990),
        "by or naming Ana Ruiz" => workspace_gallery_path(community, tag: [ tag ], to: 1990),
        "up to 1990" => workspace_gallery_path(community, tag: [ tag ], person: person))
      expect(parsed_page.css("select[name='to'] option").map { it["value"] }).to eq([ "", "1987", "1990" ])
      expect(parsed_page.at_css("select[name='to'] option[selected]")["value"]).to eq("1990")
    end

    it "neither finds a memory by a date kept from the viewer nor offers its year" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      memory = memory_with("Skaters", community: community, author: author)
      memory.update!(happened: "1987")
      photo_on(memory, by: author, alt_text: "The pond").hide_for!(viewer)
      sign_in(viewer)

      expect(photos_shown(community)).to eq({ memory.id => [ "Skaters" ] })
      expect(parsed_page.css("select[name='from']")).to be_empty
      expect(photos_shown(community, from: "1987")).to be_empty
    end

    it "offers a guest no people, and refuses a person asked for by address" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author, visible_to_guests: true)
      photo_on(memory, by: author)
      sign_in(member_in(community, :viewer))

      photos_shown(community)
      expect(parsed_page.css("[data-gallery-filters] input[name='person']")).to be_empty

      get workspace_gallery_path(community, person: membership_of(author, community).id)
      expect_refused_on_community_page(community)
    end
  end
end
