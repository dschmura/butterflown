require "rails_helper"

# An admin hiding what they came across: at once, with a reason, filed as a flag another admin decides.
# /docs/developer/moderation
RSpec.describe "Hiding something at once, as an admin", type: :request, community_members: true, taking_part: true do
  def hide(reason: "It names a student.", memory:, community:) = post(workspace_direct_hides_path(community),
    params: { flag: { flaggable_type: "Memory", flaggable_id: memory.id, reason: reason } })

  it "is offered among an admin's actions on a memory" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    sign_in(pat)

    get workspace_memory_path(community, memory)

    expect(parsed_page.at_css("a[href='#{new_workspace_direct_hide_path(community, flaggable_type: 'Memory', flaggable_id: memory.id)}']")).to be_present
  end

  it "asks for a reason, then hides it and files a flag for another admin" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    sign_in(pat)

    hide(reason: "", memory:, community:)
    expect(response).to have_http_status(:unprocessable_content)
    expect(Flag.count).to eq(0)

    hide(memory:, community:)
    expect(flash[:notice]).to eq(I18n.t("workspaces.direct_hides.create.hidden"))
    expect(Flag.sole).to have_attributes(flagger: pat, hidden_directly: true, hid_at: be_present)
    expect(memory.resources.first.reload.hidden_at).to be_present
    expect(Moderation::Queue.new(community, sam).flags).to eq([ Flag.sole ])

    hide(memory:, community:)
    expect(flash[:alert]).to eq(I18n.t("workspaces.direct_hides.create.already"))
    expect(Flag.count).to eq(1)
  end

  it "is not offered to a member, and refused to one" do
    community = lakeside
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    ben = person_in(community, "Ben", "Okafor")
    sign_in(ben)

    get workspace_memory_path(community, memory)
    expect(response.body).not_to include(new_workspace_direct_hide_path(community, flaggable_type: "Memory", flaggable_id: memory.id))

    hide(memory:, community:)
    expect_refused_on_community_page(community)
    expect(Flag.count).to eq(0)
  end
end
