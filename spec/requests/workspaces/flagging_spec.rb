require "rails_helper"

RSpec.describe "Flagging", type: :request, community_members: true, taking_part: true do
  def flag(type, id, reason: "It mocks a teacher by name.")
    post workspace_flags_path(community), params: { flag: { flaggable_type: type, flaggable_id: id, reason: reason } }
  end

  let(:community) { lakeside }
  let(:author) { member_in(community) }
  let(:memory) { community_memory(community, author) }
  let(:flagger) { member_in(community) }

  it "flags a memory, a reflection or a comment with a reason, and changes nothing anyone sees" do
    reflection = memory.add_reflection(by: member_in(community), body: "Hm.")
    comment = Comment.create!(commentable: memory, author: member_in(community), body: "Ha.")
    sign_in(flagger)

    get new_workspace_flag_path(community, flaggable_type: "Memory", flaggable_id: memory.id)
    expect(parsed_page.text).to include(I18n.t("workspaces.flags.new.lede"))
    flag("Memory", memory.id)
    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(flash[:notice]).to eq(I18n.t("workspaces.flags.create.sent"))
    flag("MemoryResource", reflection.id)
    flag("Comment", comment.id)

    expect(Flag.where(flagger: flagger).map(&:flaggable)).to contain_exactly(memory, reflection, comment)
    expect(Flag.where(hid_at: nil).count).to eq(3)
    expect(Memory.visible_to(flagger)).to include(memory)
    expect(MemoryResource.visible_to(member_in(community))).to include(reflection)
  end

  it "takes only a known kind of thing, and only one the flagger can see" do
    hidden = community_memory(community, author, visibility: "only_me")
    sign_in(flagger)

    flag("Workspace", community.id)
    flag("Memory", hidden.id)

    expect(Flag.count).to eq(0)
  end

  it "keeps the reason and says what's missing when it is left out" do
    sign_in(flagger)

    flag("Memory", memory.id, reason: "")

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']")).to be_present
  end

  it "never takes who flagged, the outcome or a hide from the form" do
    sign_in(flagger)

    post workspace_flags_path(community), params: { flag: { flaggable_type: "Memory", flaggable_id: memory.id, reason: "Unkind.",
      flagger_id: author.id, outcome: "removed", hid_at: Time.current, resolved_at: Time.current } }

    expect(Flag.sole).to have_attributes(flagger: flagger, outcome: nil, hid_at: nil, resolved_at: nil)
    expect(memory.own_parts.first.reload.hidden_at).to be_nil
  end

  it "isn't offered on your own memory" do
    sign_in(author)

    get workspace_memory_path(community, memory)

    expect(parsed_page.at_css("a[href^='#{new_workspace_flag_path(community)}']")).to be_nil
  end
end
