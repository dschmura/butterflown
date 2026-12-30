require "rails_helper"

RSpec.describe "Saving a memory as a draft", type: :request, community_members: true, taking_part: true do
  def form(visibility:, friend:, **memory)
    { memory: { visibility: visibility, person_ids: [ "", friend.id.to_s ], **memory,
                own_resources_attributes: { "0" => { kind: "written_reflection", words: "The boathouse smelled of cedar." } } } }
  end

  it "offers to keep a new memory as a private draft beside Save memory, which stays the one Enter presses" do
    community = lakeside
    author = member_in(community)
    sign_in(author)

    get new_workspace_memory_path(community)

    expect(parsed_page.css("[data-save-bar] [type=submit]").map { |button| button["value"] })
      .to eq([ I18n.t("workspaces.memories.form.save"), I18n.t("workspaces.memories.form.save_draft") ])
  end

  it "keeps it to the author whatever audience was picked, and drops the people chosen" do
    community = lakeside
    author = member_in(community)
    friend = member_in(community)
    sign_in(author)

    post workspace_memories_path(community), params: form(visibility: "specific_people", friend:).merge(draft: "1")

    memory = Memory.unscoped.sole
    expect(memory).to have_attributes(visibility: "only_me")
    expect(memory.person_ids).to be_empty
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.visible_to(friend)).not_to include(memory)
  end

  it "saves to the chosen audience when Save memory is used" do
    community = lakeside
    author = member_in(community)
    friend = member_in(community)
    sign_in(author)

    post workspace_memories_path(community), params: form(visibility: "community", friend:)

    expect(Memory.unscoped.sole.visibility).to eq("community")
  end

  it "isn't offered when changing a memory, where the audience is changed in place" do
    community = lakeside
    author = member_in(community)
    sign_in(author)

    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Words." } ], visibility: "community").tap(&:save!)

    get edit_workspace_memory_path(community, memory)

    expect(parsed_page.at_css("[name=draft]")).to be_nil
  end
end
