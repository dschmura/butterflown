require "rails_helper"

# A community's pages in the header, on wide screens, in place of the sidebar. /docs/developer/screens
RSpec.describe "A community's top bar", type: :request, community_members: true, taking_part: true do
  def bar = parsed_page.at_css("header [data-community-nav]")

  def pages_in_bar = bar.css("ul a").map { |link| link.text.strip }

  def current_in_bar = bar.css("ul a[aria-current]").map { |link| [ link.text.strip, link["aria-current"] ] }

  it "offers a member the community's pages, sharing and searching, and no sidebar" do
    community = lakeside
    sign_in(member_in(community))

    get workspace_path(community)

    expect(pages_in_bar).to eq(%w[Memories Timeline Gallery People])
    expect(parsed_page.css("header a").map { it["href"] }).to include(new_workspace_memory_path(community), workspace_search_path(community))
    expect(parsed_page.css("aside[aria-label='#{I18n.t("workspaces.sidebar.aria_label")}']")).to be_empty
  end

  it "offers moderation to an admin, and a guest only what they can open" do
    community = lakeside
    sign_in(member_in(community, :admin))
    get workspace_path(community)
    expect(pages_in_bar).to eq(%w[Memories Timeline Gallery People Moderation])

    sign_in(member_in(community, :viewer))
    get workspace_path(community)
    expect(pages_in_bar).to eq(%w[Memories Timeline Gallery])
    expect(parsed_page.css("[data-community-tabs] li").map { it.text.strip }).to eq(%w[Memories Timeline Gallery])
  end

  it "marks the page someone is on, and the one a memory belongs to" do
    community = lakeside
    member = member_in(community)
    memory = community_memory(community, member)
    sign_in(member)

    get workspace_timeline_path(community)
    expect(current_in_bar).to eq([ %w[Timeline page] ])

    get workspace_memory_path(community, memory)
    expect(current_in_bar).to eq([ %w[Memories true] ])

    get workspace_search_path(community)
    expect(current_in_bar).to be_empty
  end

  it "keeps the sidebar in the community's settings, which the bar's menu leads to" do
    community = lakeside
    sign_in(member_in(community))
    get workspace_path(community)
    settings = bar.at_css("[role=menu] a[href='#{workspace_members_path(community)}']")
    expect(settings.text.strip).to eq("Settings")

    get settings["href"]

    expect(bar).to be_nil
    expect(parsed_page.css("aside[aria-label='#{I18n.t("workspaces.sidebar.aria_label")}']")).to be_present
  end

  it "keeps the sidebar on a member's own record too, and marks Moderation on the audit log" do
    community = lakeside
    member = membership_of(member_in(community), community)
    sign_in(member_in(community, :admin))

    get workspace_member_record_path(community, member)
    expect(response).to have_http_status(:ok)
    expect(bar).to be_nil
    expect(parsed_page.at_css("aside a[aria-current='page']").text.strip).to eq("Settings")

    get workspace_audit_log_path(community)
    expect(current_in_bar).to eq([ %w[Moderation true] ])
  end

  it "offers no way round the joining steps to someone still taking them" do
    community = lakeside
    member = member_in(community)
    membership_of(member, community).update!(joining_step: "welcome")
    sign_in(member)

    get workspace_joining_path(community)
    follow_redirect! while response.redirect?

    expect(response).to have_http_status(:ok)
    expect(bar).to be_nil
    expect(parsed_page.css("[data-community-tabs], aside[aria-label='#{I18n.t("workspaces.sidebar.aria_label")}']")).to be_empty
  end
end
