require "rails_helper"

# Leaving a community from its leave page: what happens, the choice to take your name off, and where your own
# memories wait. A community's only owner is told why they can't go yet. /docs/developer/leaving
RSpec.describe "Leaving a community", type: :request, community_members: true, taking_part: true do
  it "says what leaving does, then leaves, keeping the name on what they shared" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    memory = community_memory(community, ana, body: "The boathouse at dawn.")
    sign_in(ana)

    get new_workspace_leaving_path(community)
    expect(response).to have_http_status(:ok)
    expect(parsed_page.css("[data-leaving-effects] li").size).to eq(5)
    expect(parsed_page.at_css("[data-withdraw-first]")).to be_present

    post workspace_leaving_path(community), params: { leaving: { remove_name: "0" } }

    expect(response).to redirect_to(exit_path(community))
    expect(flash[:notice]).to eq(I18n.t("workspaces.leavings.create.left", community: "Lakeside School"))
    expect(membership_of(ana, community)).to have_attributes(departure: "left", name_removed: false, discarded_at: be_present)
    expect(memory.reload.credit).to have_attributes(name: "Ana Ruiz", former_member?: true)
  end

  it "takes their name off what they shared when they ask" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    memory = community_memory(community, ana)
    sign_in(ana)

    post workspace_leaving_path(community), params: { leaving: { remove_name: "1" } }

    expect(membership_of(ana, community).name_removed).to be(true)
    expect(memory.reload.credit).to have_attributes(name: nil, former_member?: true)
  end

  it "tells a community's only owner to choose someone first, and keeps them" do
    community = lakeside
    owner = owner_in(community)

    sign_in(owner)

    get new_workspace_leaving_path(community)
    expect(parsed_page.at_css("[data-only-owner]")).to be_present
    expect(parsed_page.at_css("form[action='#{workspace_leaving_path(community)}']")).to be_nil

    post workspace_leaving_path(community), params: { leaving: { remove_name: "0" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(membership_of(owner, community).kept?).to be(true)
  end

  it "counts only an owner who is still there: one who left, or whose account waits to be deleted, doesn't" do
    community = lakeside
    owner = owner_in(community)

    gone = person_in(community, "Sam", "Hale", :owner)
    pending = person_in(community, "Rosa", "Diaz", :owner)
    membership_of(gone, community).leave!
    pending.request_deletion!
    sign_in(owner)

    post workspace_leaving_path(community)

    expect(response).to have_http_status(:unprocessable_content)
    expect(membership_of(owner, community).kept?).to be(true)
  end

  it "lets an owner go when the community has another" do
    community = lakeside
    owner = owner_in(community)

    person_in(community, "Sam", "Hale", :owner)
    sign_in(owner)

    post workspace_leaving_path(community)

    expect(response).to redirect_to(exit_path(community))
    expect(membership_of(owner, community).kept?).to be(false)
  end

  it "answers someone outside the community as for a community that never was" do
    community = lakeside
    owner_in(community)

    sign_in(create(:user))
    expected = answer_of(new_workspace_leaving_path("no-such-place"))

    expect(expected.first).to eq(302)
    expect(answer_of(new_workspace_leaving_path(community))).to eq(expected)
    expect(answer_of { post workspace_leaving_path(community) }).to eq(expected)
    expect(community.memberships.kept.count).to eq(1)
  end

  it "asks a signed-out visitor to sign in" do
    community = lakeside
    owner_in(community)

    get new_workspace_leaving_path(community)

    expect(response).to redirect_to(new_session_path)
  end

  it "keeps leaving to a sensible number an hour" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    with_real_rate_limits
    sign_in(ana)
    communities = Array.new(Workspaces::LeavingsController::LEAVES_AN_HOUR) { |i| community_with(ana, name: "Club #{i}") }
    communities.each { |club| post workspace_leaving_path(club) }

    post workspace_leaving_path(community)

    expect(communities.map { |club| membership_of(ana, club).kept? }).to all(be(false))
    expect(response).to redirect_to(new_workspace_leaving_path(community))
    expect(flash[:alert]).to eq(I18n.t("workspaces.leavings.rate_limited"))
    expect(membership_of(ana, community).kept?).to be(true)

    ben = person_in(community, "Ben", "Okafor")
    sign_in(ben)
    post workspace_leaving_path(community)
    expect(membership_of(ben, community).kept?).to be(false)
  end
end
