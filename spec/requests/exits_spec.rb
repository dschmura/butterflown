require "rails_helper"

# A former member's own pages: their memories and reflections from each community they went from, for 90 days, to
# download or delete; removed for cause, to download only. /docs/developer/leaving
RSpec.describe "Exit pages", type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  let(:community) { lakeside }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }
  let(:pat) { person_in(community, "Pat", "Lee", :admin) }

  def private_memory(author, body)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ], visibility: "only_me").tap(&:save!)
  end

  def listed(kind) = parsed_page.css("[data-exit-#{kind}]").map { |row| row["data-exit-#{kind}"].to_i }

  it "lists the communities they left, and shows their own memories and reflections from each" do
    shared = community_memory(community, ana, body: "The boathouse at dawn.")
    draft = private_memory(ana, "A draft about the dock.")
    community_memory(community, ben, body: "Ben's own memory.")
    reflection = create(:memory_resource, memory: community_memory(community, ben, body: "The regatta."), contributor: ana, body: "I rowed that day.")
    create(:memory_resource, memory: shared, contributor: ben, body: "Ben was there too.")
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

  it "deletes one of their memories, and one of their reflections, for good" do
    draft = private_memory(ana, "A draft.")
    reflection = create(:memory_resource, memory: community_memory(community, ben), contributor: ana, body: "I rowed that day.")
    membership_of(ana, community).leave!
    sign_in(ana)

    delete exit_memory_path(community, draft)
    expect(response).to redirect_to(exit_path(community))
    expect(flash[:notice]).to eq(I18n.t("exits.memories.destroy.deleted"))
    expect(draft.reload.discarded_at).to be_present

    delete exit_reflection_path(community, reflection)
    expect(flash[:notice]).to eq(I18n.t("exits.reflections.destroy.deleted"))
    expect(MemoryResource.exists?(reflection.id)).to be(false)
  end

  it "lets someone removed for cause download but not delete, and offers no delete" do
    draft = private_memory(ana, "A draft.")
    reflection = create(:memory_resource, memory: community_memory(community, ben), contributor: ana, body: "Mine.")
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

  it "answers another person's page, a community they're still in, and one past its 90 days as one that never was" do
    bens = private_memory(ben, "Ben's draft.")
    membership_of(ben, community).leave!
    old = community_with(ana, name: "Riverside Band")
    travel_to(91.days.ago) { membership_of(ana, old).leave! }
    sign_in(ana)

    not_found = answer_of(exit_path("no-such-place"))
    [ exit_path(community), exit_path(old), exit_download_path(community) ].each { |path| expect(answer_of(path)).to eq(not_found) }
    expect(answer_of { delete exit_memory_path(community, bens) }).to eq(not_found)
    expect(bens.reload.discarded_at).to be_nil
  end

  it "never deletes someone else's memory or reflection through their own page" do
    membership_of(ana, community).leave!
    bens = private_memory(ben, "Ben's draft.")
    bens_reflection = create(:memory_resource, memory: community_memory(community, pat), contributor: ben, body: "His.")
    sign_in(ana)

    not_found = answer_of { delete exit_memory_path(community, 0) }
    expect(answer_of { delete exit_memory_path(community, bens) }).to eq(not_found)
    expect(answer_of { delete exit_reflection_path(community, bens_reflection) }).to eq(not_found)
    expect(bens.reload.discarded_at).to be_nil
    expect(MemoryResource.exists?(bens_reflection.id)).to be(true)
  end

  it "asks a signed-out visitor to sign in" do
    [ exits_path, exit_path(community), exit_download_path(community) ].each do |path|
      get path
      expect(response).to redirect_to(new_session_path)
    end
  end

  it "downloads their own words from one community as a page to keep, never anyone else's" do
    shared = community_memory(community, ana, body: "The boathouse at dawn.")
    create(:memory_resource, memory: shared, contributor: ben, body: "Ben was there too.")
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

  it "links each of their photos to its original, unless moderation has it hidden" do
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
    community_memory(community, ana, body: "Memory.")
    create(:memory_resource, memory: community_memory(community, ben), contributor: ana, body: "Reflection.")
    membership_of(ana, community).leave!
    sign_in(ana)
    few = selects_for(exit_path(community))

    membership_of(ana, community).update_columns(discarded_at: nil, departure: nil)
    3.times { |i| community_memory(community, ana, body: "Memory #{i}.") }
    2.times { |i| create(:memory_resource, memory: community_memory(community, ben), contributor: ana, body: "Reflection #{i}.") }
    membership_of(ana, community).leave!

    expect(selects_for(exit_path(community))).to eq(few)
  end

  it "keeps deleting to a sensible number an hour" do
    with_real_rate_limits
    drafts = Array.new(ExitPageScoped::DELETIONS_AN_HOUR + 1) { |i| private_memory(ana, "Draft #{i}.") }
    membership_of(ana, community).leave!
    sign_in(ana)

    drafts.first(ExitPageScoped::DELETIONS_AN_HOUR).each { |draft| delete exit_memory_path(community, draft) }
    delete exit_memory_path(community, drafts.last)

    expect(flash[:alert]).to eq(I18n.t("exits.rate_limited"))
    expect(drafts.last.reload.discarded_at).to be_nil
  end
end
