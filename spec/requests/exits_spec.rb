require "rails_helper"

# A former member's own pages: their memories and reflections from each community they went from, for 90 days, to
# download or delete; removed for cause, or the community archived, to download only. /docs/developer/leaving
RSpec.describe "Exit pages", type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  def listed(kind) = parsed_page.css("[data-exit-#{kind}]").map { |row| row["data-exit-#{kind}"].to_i }

  def reflection_by(writer, on:, body: "I rowed that day.") = create(:memory_resource, memory: on, contributor: writer, body: body)

  it "lists the communities they left, and shows their own memories and reflections from each" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    shared = community_memory(community, ana, body: "The boathouse at dawn.")
    draft = private_memory(community, ana, body: "A draft about the dock.")
    community_memory(community, ben, body: "Ben's own memory.")
    reflection = reflection_by(ana, on: community_memory(community, ben, body: "The regatta."))
    reflection_by(ben, on: shared, body: "Ben was there too.")
    membership_of(ana, community).leave!
    sign_in(ana)

    get exits_path
    expect(parsed_page.css("[data-exit-page]").map { |row| row["data-exit-page"] }).to eq([ community.slug ])

    get exit_path(community)
    expect(response).to have_http_status(:ok)
    expect(listed(:memory)).to contain_exactly(shared.id, draft.id)
    expect(listed(:reflection)).to eq([ reflection.id ])
    expect(response.body).to include("The boathouse at dawn.", "I rowed that day.")
    expect(response.body).not_to include("Ben was there too.", "Ben&#39;s own memory.", "The regatta.")
  end

  it "lists the photos they added beside a reflection, with their originals, since deleting it takes them too" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    theirs = community_memory(community, ben)
    reflection_by(ana, on: theirs)
    photo = photo_on(theirs, by: ana, alt_text: "The cox's seat")
    photo_on(theirs, by: ben, alt_text: "Ben's oar")
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_path(community)

    row = parsed_page.at_css("[data-exit-reflection]")
    expect(row.css("[data-exit-photo]").map { |line| line["data-exit-photo"].to_i }).to eq([ photo.id ])
    expect(row.css("a").map { |link| link["href"] }).to include(memory_photo_original_path(photo))
    expect(response.body).not_to include("Ben&#39;s oar")
    expect(response.body).to include(I18n.t("exits.show.delete_reflection_question", item: "“I rowed that day.”"))
  end

  it "names every item uniquely, numbering two that would read the same" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    2.times { community_memory(community, ana, body: "The regatta.") }
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_path(community)

    names = parsed_page.css("[data-exit-delete] button .sr-only").map { |name| name.text.squish }
    expect(names).to contain_exactly("“The regatta.”, 1", "“The regatta.”, 2")
  end

  it "deletes one of their memories, and one of their reflections, then lands on the page's heading" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    draft = private_memory(community, ana)
    reflection = reflection_by(ana, on: community_memory(community, ben))
    membership_of(ana, community).leave!
    sign_in(ana)

    delete exit_memory_path(community, draft)
    expect(response).to redirect_to(exit_path(community))
    expect(flash[:notice]).to eq(I18n.t("exits.memories.destroy.deleted"))
    expect(draft.reload.discarded_at).to be_present

    delete exit_reflection_path(community, reflection)
    expect(flash[:notice]).to eq(I18n.t("exits.reflections.destroy.deleted"))
    expect(MemoryResource.exists?(reflection.id)).to be(false)

    follow_redirect!
    expect(parsed_page.at_css("h1[data-exit-heading]")["autofocus"]).to be_present
    expect(parsed_page.css("main [role='status']").map(&:text).join).to include(I18n.t("exits.show.empty"))
  end

  it "lets someone removed for cause download but not delete, and offers no delete" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    pat = person_in(community, "Pat", "Lee", :admin)

    draft = private_memory(community, ana)
    reflection = reflection_by(ana, on: community_memory(community, ben), body: "Mine.")
    membership_of(ana, community).remove_for_cause!(by: pat, reason: "Harassment.")
    sign_in(ana)

    get exit_path(community)
    expect(parsed_page.css("[data-exit-delete]")).to be_empty
    ends_on = I18n.l((membership_of(ana, community).discarded_at + 90.days).to_date, format: :long)
    expect(parsed_page.at_css("[data-days-left]").text.squish).to eq(I18n.t("exits.show.until_keep_only", date: ends_on, count: 90))

    not_found = answer_of { delete exit_memory_path(community, 0) }
    expect(answer_of { delete exit_memory_path(community, draft) }).to eq(not_found)
    expect(answer_of { delete exit_reflection_path(community, reflection) }).to eq(not_found)
    expect(draft.reload.discarded_at).to be_nil
    expect(MemoryResource.exists?(reflection.id)).to be(true)

    get exit_download_path(community)
    expect(response).to have_http_status(:ok)
  end

  it "keeps an archived community's page for downloading only, since nothing there can change" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    draft = private_memory(community, ana)
    membership_of(ana, community).leave!
    community.archive!
    sign_in(ana)

    get exit_path(community)
    expect(parsed_page.css("[data-exit-delete]")).to be_empty
    expect(answer_of { delete exit_memory_path(community, draft) }).to eq(answer_of { delete exit_memory_path(community, 0) })
    expect(draft.reload.discarded_at).to be_nil

    get exit_download_path(community)
    expect(response).to have_http_status(:ok)
  end

  it "keeps the page on the 89th day after leaving" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    draft = private_memory(community, ana)
    travel_to(89.days.ago) { membership_of(ana, community).leave! }
    sign_in(ana)

    get exit_path(community)

    expect(listed(:memory)).to eq([ draft.id ])
  end

  it "answers a page past its 90 days, in a closed or suspended community, someone else's, or a current member's as one that never was" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    bens = private_memory(community, ben, body: "Ben's draft.")
    membership_of(ben, community).leave!
    old = community_with(ana, name: "Riverside Band")
    travel_to(91.days.ago) { membership_of(ana, old).leave! }
    closed = community_with(ana, name: "Hillcrest Camp").tap { |place| membership_of(ana, place).leave! }
    closed.discard!
    suspended = community_with(ana, name: "Oakwood Club").tap { |place| membership_of(ana, place).leave! }
    suspended.update!(suspended_at: Time.current)
    sign_in(ana)

    not_found = answer_of(exit_path("no-such-place"))
    [ community, old, closed, suspended ].each do |place|
      expect(answer_of(exit_path(place))).to eq(not_found)
      expect(answer_of(exit_download_path(place))).to eq(not_found)
    end
    expect(answer_of { delete exit_memory_path(community, bens) }).to eq(not_found)
    expect(answer_of { delete exit_reflection_path(community, 0) }).to eq(not_found)
    expect(bens.reload.discarded_at).to be_nil
  end

  it "never deletes someone else's memory or reflection through their own page" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    pat = person_in(community, "Pat", "Lee", :admin)

    membership_of(ana, community).leave!
    bens = private_memory(community, ben, body: "Ben's draft.")
    bens_reflection = reflection_by(ben, on: community_memory(community, pat), body: "His.")
    sign_in(ana)

    not_found = answer_of { delete exit_memory_path(community, 0) }
    expect(answer_of { delete exit_memory_path(community, bens) }).to eq(not_found)
    expect(answer_of { delete exit_reflection_path(community, bens_reflection) }).to eq(not_found)
    expect(bens.reload.discarded_at).to be_nil
    expect(MemoryResource.exists?(bens_reflection.id)).to be(true)
  end

  it "asks a signed-out visitor to sign in" do
    community = lakeside

    [ exits_path, exit_path(community), exit_download_path(community) ].each do |path|
      get path
      expect(response).to redirect_to(new_session_path)
    end
  end

  it "names the files they added, on the page and in the one they download" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    community.post_memory(author: ana, resources: [ { alt: "The letter home" }, {}, {} ].map { |node|
      { kind: "file", words: file_node(uploaded_into(community, by: ana), **node) }
    }).save!
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_path(community)
    listed = parsed_page.css("[data-exit-file]").map { |file| file.at_css("p").text }
    get exit_download_path(community)

    expect(listed).to eq([ "A picture: The letter home", "File 2: A picture", "File 3: A picture" ])
    expect(parsed_page.css("article .meta").map(&:text)).to include(*listed)
  end

  it "gives them the original of each file they added, unless moderation has it hidden" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    shown, hidden = Array.new(2) { uploaded_into(community, by: ana) }
    memory = community.post_memory(author: ana, resources: [ shown, hidden ].map { |file| { kind: "file", words: file_node(file) } }).tap(&:save!)
    [ shown, hidden ].each { |file| finish_preparing(file) }
    memory.resources.order(:id).last.update_columns(hidden_at: Time.current)
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_path(community)
    links = parsed_page.css("[data-exit-file]").map { |file| file.at_css("a")&.[]("href") }
    get links.first

    expect(links.last).to be_nil
    expect(response).to have_http_status(:ok)
    expect(response.body.b).to eq(fixture_bytes("gps.jpg").b)
  end

  it "downloads their own words from one community as a page to keep, never anyone else's" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    shared = community_memory(community, ana, body: "The boathouse at dawn.")
    reflection_by(ben, on: shared, body: "Ben was there too.")
    photo_on(shared, by: ana, alt_text: "The dock in fog")
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_download_path(community)

    expect(response.media_type).to eq("text/html")
    expect(response.headers["Content-Disposition"]).to include("attachment", "#{community.slug}-memories.html")
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.body).to include("The boathouse at dawn.", "The dock in fog")
    expect(response.body).not_to include("Ben was there too.")
  end

  it "keeps markup out of the downloaded page: words scrubbed, descriptions escaped" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    memory = community_memory(community, ana, body: "Fish & chips <script>alert(1)</script>")
    photo_on(memory, by: ana, alt_text: "<img src=x onerror=alert(2)> & more")
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_download_path(community)

    expect(response.body).not_to include("<script>alert(1)", "<img src=x")
    expect(response.body).to include("Fish &amp; chips", "&lt;img src=x onerror=alert(2)&gt; &amp; more")
  end

  it "links each of their photos to its original, unless moderation has it hidden" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    shared = community_memory(community, ana)
    shown = photo_on(shared, by: ana, alt_text: "The dock in fog")
    hidden = photo_on(shared, by: ana, alt_text: "The boathouse")
    hidden.update_columns(hidden_at: Time.current)
    membership_of(ana, community).leave!
    sign_in(ana)

    get exit_path(community)

    hrefs = parsed_page.css("[data-exit-memory] a").map { |link| link["href"] }
    expect(hrefs).to include(memory_photo_original_path(shown))
    expect(hrefs).not_to include(memory_photo_original_path(hidden))
  end

  it "reads the same number of queries however many memories the page holds" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    community_memory(community, ana, body: "Memory.")
    reflection_by(ana, on: community_memory(community, ben), body: "Reflection.")
    membership_of(ana, community).leave!
    sign_in(ana)
    few = selects_for(exit_path(community))

    membership_of(ana, community).update_columns(discarded_at: nil, departure: nil)
    3.times { |i| community_memory(community, ana, body: "Memory #{i}.") }
    2.times { |i| reflection_by(ana, on: community_memory(community, ben), body: "Reflection #{i}.") }
    membership_of(ana, community).leave!

    expect(selects_for(exit_path(community))).to eq(few)
  end

  describe "limits, counted per person" do
    before { with_real_rate_limits }

    it "keeps deleting to a sensible number an hour, without stopping anyone else" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")

      drafts = Array.new(ExitPageScoped::DELETIONS_AN_HOUR + 1) { |i| private_memory(community, ana, body: "Draft #{i}.") }
      bens = private_memory(community, ben, body: "Ben's draft.")
      [ ana, ben ].each { |person| membership_of(person, community).leave! }
      sign_in(ana)

      drafts.first(ExitPageScoped::DELETIONS_AN_HOUR).each { |draft| delete exit_memory_path(community, draft) }
      expect(Memory.where(id: drafts.first(ExitPageScoped::DELETIONS_AN_HOUR).map(&:id)).where(discarded_at: nil)).to be_empty
      delete exit_memory_path(community, drafts.last)
      expect(flash[:alert]).to eq(I18n.t("exits.rate_limited"))
      expect(drafts.last.reload.discarded_at).to be_nil

      sign_in(ben)
      delete exit_memory_path(community, bens)
      expect(bens.reload.discarded_at).to be_present
    end

    it "keeps downloading to a sensible number an hour, without stopping anyone else" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")

      [ ana, ben ].each { |person| membership_of(person, community).leave! }
      sign_in(ana)

      Exits::DownloadsController::DOWNLOADS_AN_HOUR.times do
        get exit_download_path(community)
        expect(response).to have_http_status(:ok)
      end
      get exit_download_path(community)
      expect(flash[:alert]).to eq(I18n.t("exits.rate_limited"))

      sign_in(ben)
      get exit_download_path(community)
      expect(response).to have_http_status(:ok)
    end
  end
end
