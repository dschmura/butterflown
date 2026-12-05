require "rails_helper"

RSpec.describe "Hiding something for yourself", type: :request, community_members: true, taking_part: true do
  it "asks first for a whole memory, saying what goes with it, then hides it for them alone with a way back" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    viewer = member_in(community)

    sign_in(viewer)

    get new_workspace_memory_hide_path(community, memory)
    expect(parsed_page.text).to include(I18n.t("workspaces.memories.hides.new.lede"))
    post workspace_memory_hide_path(community, memory)

    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:undo]).to include("message" => I18n.t("workspaces.memories.hides.create.hidden", app_name: I18n.t("application.name")),
      "workspace" => community.slug, "memory_id" => memory.id)
    expect(Memory.hidden_for(viewer)).to eq([ memory ])
    expect(Memory.visible_to(member_in(community))).to include(memory)

    delete workspace_memory_hide_path(community, memory)
    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.hides.destroy.shown"))
    expect(Memory.hidden_for(viewer)).to be_empty
  end

  it "hides a reflection at once, from the memory page, and brings it back" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    viewer = member_in(community)

    reflection = memory.add_reflection(by: member_in(community), body: "Someone else's.")
    sign_in(viewer)

    post workspace_memory_resource_hide_path(community, reflection)

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(flash[:undo]).to include("workspace" => community.slug, "memory_resource_id" => reflection.id)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("[data-reflection='#{reflection.id}']")).to be_nil
    delete workspace_memory_resource_hide_path(community, reflection)
    expect(flash[:notice]).to eq(I18n.t("workspaces.memory_resources.hides.destroy.shown"))
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("[data-reflection='#{reflection.id}']")).to be_present
  end

  it "puts Undo first in the page, in a polite status, focused, until it is closed" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    viewer = member_in(community)

    sign_in(viewer)

    post workspace_memory_hide_path(community, memory)
    follow_redirect!

    notice = parsed_page.at_css("main [data-undo-notice]")
    expect(notice.at_css("[role='status']").text).to include(I18n.t("workspaces.memories.hides.create.hidden", app_name: I18n.t("application.name")))
    undo = notice.at_css("form[action='#{workspace_memory_hide_path(community, memory)}']")
    expect(undo.at_css("input[name='_method'][value='delete']")).to be_present
    expect(undo.at_css("button[autofocus]")).to be_present
    expect(parsed_page.at_css("main").element_children.first.key?("data-undo-notice")).to be(true)
    expect(parsed_page.at_css("[aria-live='assertive'] [data-undo-notice]")).to be_nil
  end

  it "never hides your own memory or your own reflection, and offers neither" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    viewer = member_in(community)

    mine = memory.add_reflection(by: viewer, body: "Mine.")
    sign_in(author)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("a[href='#{new_workspace_memory_hide_path(community, memory)}']")).to be_nil
    post workspace_memory_hide_path(community, memory)
    expect(Memory.hidden_for(author)).to be_empty

    sign_in(viewer)
    post workspace_memory_resource_hide_path(community, mine)
    expect(PersonalHide.where(user: viewer)).to be_empty
  end

  it "lists what they hid on My Butterflown, with a way to show each again" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    viewer = member_in(community)

    reflection = memory.add_reflection(by: member_in(community), body: "Someone else's.")
    other = community_memory(community, author)
    reflection.hide_for!(viewer)
    other.hide_for!(viewer)
    sign_in(viewer)

    get home_path

    hidden = parsed_page.at_css("[data-home-section='hidden']")
    expect(hidden).to be_present
    expect(hidden.css("form[action='#{workspace_memory_hide_path(community, other)}']")).to be_present
    expect(hidden.css("form[action='#{workspace_memory_resource_hide_path(community, reflection)}']")).to be_present
    expect(hidden.text).not_to include("Someone else's.")
  end
end
