require "rails_helper"

# Your memories and Your photos keep the pages of a community in reach: the last one opened. /docs/developer/screens
RSpec.describe "A community's bar on a person's own pages", type: :request, community_members: true, taking_part: true do
  def community_in_bar = parsed_page.at_css("header [data-community-nav] ul a")&.[]("href")

  it "leads to the community's pages, from the header and from the foot of a phone" do
    community = lakeside
    sign_in(member_in(community))

    [ home_path, photos_path ].each do |page|
      get page

      expect(response).to have_http_status(:ok)
      links = [ workspace_path(community), workspace_timeline_path(community), workspace_gallery_path(community), workspace_people_path(community) ]
      expect(parsed_page.css("header [data-community-nav] ul a").map { it["href"] }).to eq(links)
      expect(parsed_page.css("[data-community-tabs] a").map { it["href"] }).to match_array([ *links, new_workspace_memory_path(community) ])
      expect(parsed_page.css("header [data-community-nav] ul a[aria-current]")).to be_empty
    end
  end

  it "is for the last community opened, even going back to one opened a moment ago" do
    first = lakeside
    second = lakeside(name: "Hillcrest Camp")
    member = member_in(first)
    create(:membership, workspace: second, user: member)
    sign_in(member)

    get workspace_path(first)
    travel 1.second
    get workspace_path(second)
    get home_path
    expect(community_in_bar).to eq(workspace_path(second))

    travel 1.second
    get workspace_path(first)
    get home_path
    expect(community_in_bar).to eq(workspace_path(first))
  end

  it "is for one they have never opened when that is all they have" do
    community = lakeside
    member = member_in(community)
    membership_of(member, community).update_column(:last_accessed_at, nil)
    sign_in(member)

    get home_path

    expect(community_in_bar).to eq(workspace_path(community))
  end

  it "passes over a community they can't use now: left, locked, deleted or still being joined" do
    open = lakeside
    member = member_in(open)
    membership_of(member, open).update_column(:last_accessed_at, 1.year.ago)
    left, locked, deleted, joining = Array.new(4) { |n| lakeside(name: "Community #{n}") }
    [ left, locked, deleted, joining ].each { create(:membership, workspace: it, user: member, last_accessed_at: 1.minute.ago) }
    membership_of(member, left).leave!
    locked.update_column(:suspended_at, Time.current)
    deleted.update_column(:discarded_at, Time.current)
    membership_of(member, joining).update_column(:joining_step, "guidelines")
    sign_in(member)

    get home_path
    expect(community_in_bar).to eq(workspace_path(open))

    membership_of(member, open).leave!
    get home_path
    expect(response).to have_http_status(:ok)
    expect(community_in_bar).to be_nil
  end

  it "stays when a photo is refused, and the photos themselves are sent as before" do
    community = lakeside
    sign_in(member_in(community))

    post photos_path, params: { photos: [ Rack::Test::UploadedFile.new(StringIO.new("no picture"), "image/jpeg", original_filename: "no.jpg") ] }

    expect(response).to have_http_status(:unprocessable_content)
    expect(community_in_bar).to eq(workspace_path(community))
  end
end
