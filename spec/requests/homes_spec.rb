require "rails_helper"

RSpec.describe "My Butterflown", type: :request, community_members: true do
  def posted(community, author, body, visibility: "only_me")
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ], visibility: visibility).tap(&:save!)
  end

  def section(name) = Nokogiri::HTML(response.body).at_css("[data-home-section='#{name}']")

  it "lists my drafts and what I've shared, by community, and nobody else's" do
    lakeside_school = lakeside
    hillcrest = lakeside(name: "Hillcrest Camp")
    me = member_in(lakeside_school)
    create(:membership, workspace: hillcrest, user: me)
    draft = posted(lakeside_school, me, "A draft at Lakeside.")
    posted(hillcrest, me, "A draft at Hillcrest.")
    shared = posted(lakeside_school, me, "Shared at Lakeside.", visibility: "community")
    posted(lakeside_school, member_in(lakeside_school), "Someone else's draft.")
    posted(lakeside_school, member_in(lakeside_school), "Someone else's shared memory.", visibility: "community")
    posted(lakeside_school, me, "Deleted.").discard!
    sign_in(me)

    get home_path

    expect(response).to have_http_status(:ok)
    expect(section(:drafts).text).to include("A draft at Lakeside.", "A draft at Hillcrest.", "Lakeside School", "Hillcrest Camp")
    expect(section(:drafts).css("[data-home-memory]").map { |row| row["data-home-memory"].to_i }).to include(draft.id)
    expect(section(:shared).text).to include("Shared at Lakeside.")
    expect(section(:shared).text).not_to include("A draft")
    expect(response.body).not_to include("Someone else")
    expect(response.body).not_to include("Deleted.")
    expect(section(:drafts).at_css("a[href='#{edit_workspace_memory_path(lakeside_school, draft)}']")).to be_present
    expect(section(:shared).at_css("a[href='#{workspace_memory_path(lakeside_school, shared)}']")).to be_present
  end

  it "leaves out a community I've left" do
    community = lakeside
    me = member_in(community)
    posted(community, me, "From before I left.")
    community.memberships.find_by!(user: me).leave!
    sign_in(me)

    get home_path

    expect(response.body).not_to include("From before I left.")
  end

  it "says so when there is nothing yet" do
    sign_in(create(:user))

    get home_path

    expect(section(:drafts).text).to include(I18n.t("homes.show.drafts.empty"))
    expect(section(:shared).text).to include(I18n.t("homes.show.shared.empty"))
  end

  it "asks someone signed out to sign in" do
    get home_path

    expect(response).to redirect_to(new_session_path)
  end
end
