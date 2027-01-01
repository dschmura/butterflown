require "rails_helper"

# The memory form's "This follows from…" search: memories the author can see whose words match, older ones beyond
# the newest the form lists included, keeping the one chosen while it stays in sight. /docs/developer/memories
RSpec.describe "Finding a memory to follow from", type: :request, community_members: true, taking_part: true do
  def offered = parsed_page.css("select#memory_follows_memory_id option").map { |option| option["value"] }.compact_blank.map(&:to_i)

  def placing(photo) = %(<action-text-attachment sgid="#{photo.attachable_sgid}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>)

  def as_frame = { "Turbo-Frame" => "follow-choices" }

  it "offers the memories whose words match, an older one past the form's newest included" do
    stub_const("Memory::Linking::PICKER_LIMIT", 1)
    community = lakeside
    author = member_in(community)
    older = community_memory(community, author, body: "The spring regatta.")
    community_memory(community, author, body: "Lunch.")
    sign_in(author)

    get workspace_follow_choices_path(community, q: "regatta"), headers: as_frame

    expect(response).to have_http_status(:ok)
    expect(offered).to eq([ older.id ])
    expect(parsed_page.at_css("[data-follow-status]")["data-follow-status"]).to eq(I18n.t("workspaces.follow_choices.found", count: 1))
  end

  it "names a memory whose words only place a photo by that photo", :photos do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The boathouse", community: community, author: author)
    memory.resources.kind_written_reflection.sole.update!(words: placing(photo_described(memory, "The boathouse")))
    sign_in(author)

    get workspace_follow_choices_path(community, q: "boathouse"), headers: as_frame

    expect(offered).to eq([ memory.id ])
    expect(parsed_page.css("select#memory_follows_memory_id option").last.text).to start_with("Photo: The boathouse")
  end

  it "keeps the one already chosen, and never offers the memory being changed" do
    community = lakeside
    author = member_in(community)
    chosen = community_memory(community, author, body: "Lunch.")
    mine = community_memory(community, author, body: "The regatta, after.")
    other = community_memory(community, author, body: "The regatta.")
    sign_in(author)

    get workspace_follow_choices_path(community, q: "regatta", memory_id: mine.id, chosen: chosen.id), headers: as_frame

    expect(offered).to contain_exactly(other.id, chosen.id)
    expect(parsed_page.at_css("select#memory_follows_memory_id option[selected]")["value"]).to eq(chosen.id.to_s)
  end

  it "drops a chosen memory the author can't see, as if none were chosen" do
    community = lakeside
    author = member_in(community)
    hidden = community_memory(community, member_in(community), body: "The regatta.", visibility: "only_me")
    sign_in(author)

    get workspace_follow_choices_path(community, q: "regatta", chosen: hidden.id), headers: as_frame

    expect(offered).to be_empty
    expect(parsed_page.at_css("select#memory_follows_memory_id option[selected]")).to be_nil
  end

  def frame_answer_of(path) = answer_of(path, headers: as_frame)

  it "turns away a reader, who can't write a memory, with the community's refusal" do
    community = lakeside
    reader = member_in(community, preset: "reader")
    sign_in(reader)

    expect(frame_answer_of(workspace_follow_choices_path(community, q: "regatta")))
      .to eq([ 302, workspace_url(community), I18n.t("errors.not_authorized") ])
  end

  it "answers another author's memory, one that never was, and a malformed id as not found, alike" do
    community = lakeside
    theirs = community_memory(community, member_in(community))
    sign_in(member_in(community))

    answers = [ theirs.id, Memory.maximum(:id) + 1, "not-a-number" ]
      .map { |id| frame_answer_of(workspace_follow_choices_path(community, q: "regatta", memory_id: id)) }

    expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
  end

  it "answers someone not in the community as for a community that isn't there, and asks someone signed out to sign in" do
    community = lakeside
    path = workspace_follow_choices_path(community, q: "regatta")
    signed_out = frame_answer_of(path).first(2)
    sign_in(member_in(lakeside(name: "Harbor Camp")))

    expect(frame_answer_of(path)).to eq([ 302, workspaces_url, I18n.t("workspaces.not_found") ])
    expect(signed_out).to eq([ 302, new_session_url ])
  end

  it "refuses in an archived community, as the memory form does, since nothing new is written there" do
    community = lakeside
    author = member_in(community)
    community.archive!
    sign_in(author)

    expect(frame_answer_of(workspace_follow_choices_path(community, q: "regatta")))
      .to eq([ 302, workspace_url(community), I18n.t("errors.not_authorized") ])
  end

  it "goes back to the newest memories, saying why, once the minute's searches are spent" do
    community = lakeside
    author = member_in(community)
    newest = community_memory(community, author, body: "Lunch.")
    sign_in(author)
    allow(Rails.cache).to receive(:increment).and_call_original
    allow(Rails.cache).to receive(:increment).with(a_string_including("searches"), any_args)
      .and_return(Workspaces::SearchesController::SEARCHES_A_MINUTE + 1)

    get workspace_follow_choices_path(community, q: "regatta"), headers: as_frame

    expect(offered).to eq([ newest.id ])
    expect(parsed_page.at_css("[data-follow-status]")["data-follow-status"]).to eq(I18n.t("workspaces.follow_choices.rate_limited"))
  end
end
