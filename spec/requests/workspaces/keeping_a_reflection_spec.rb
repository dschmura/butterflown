require "rails_helper"

RSpec.describe "Keeping a reflection as your own memory", :photos, type: :request, community_members: true, taking_part: true do
  it "offers it on My Butterflown once the original is gone, says what comes along, and keeps it with the chosen audience" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta, from the bank." } ],
      visibility: "community").tap(&:save!)

    reflection = memory.add_reflection(by: writer, body: "I steered.")
    photo_on(memory, by: writer, alt_text: "The cox's seat")
    sign_in(writer)
    get home_path
    expect(parsed_page.at_css("[data-home-section='keep']")).to be_nil

    memory.discard!
    get home_path
    offer = parsed_page.at_css("[data-home-section='keep']")
    expect(offer.text).to include("I steered.", I18n.t("homes.needs_you.keep.lede"))
    expect(offer.text).not_to include("The regatta")
    get new_workspace_memory_resource_keeping_path(community, reflection)
    expect(parsed_page.text).to include(I18n.t("workspaces.memory_resources.keepings.new.what_comes"), I18n.t("workspaces.memory_resources.keepings.new.nothing_else"))
    expect(parsed_page.text).not_to include("The regatta")
    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "community" } }

    kept = Memory.unscoped.order(:id).last
    expect(response).to redirect_to(workspace_memory_path(community, kept))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memory_resources.keepings.create.kept"))
    expect(kept).to have_attributes(author: writer, visibility: "community")
    expect(kept.own_parts.map { |part| part.body || part.alt_text }).to eq([ "I steered.", "The cox's seat" ])
  end

  it "isn't offered, and refuses, while the original is in sight" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta, from the bank." } ],
      visibility: "community").tap(&:save!)

    reflection = memory.add_reflection(by: writer, body: "I steered.")
    sign_in(writer)

    get new_workspace_memory_resource_keeping_path(community, reflection)
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "community" } }

    expect(Memory.where(author: writer)).to be_empty
  end

  it "refuses anyone but the writer" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta, from the bank." } ],
      visibility: "community").tap(&:save!)

    reflection = memory.add_reflection(by: writer, body: "I steered.")
    memory.discard!
    sign_in(author)

    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "community" } }

    expect(Memory.kept.where(author: author)).to be_empty
    expect(reflection.reload.kept_as_memory_id).to be_nil
  end

  it "keeps it to the writer alone unless they choose otherwise" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta, from the bank." } ],
      visibility: "community").tap(&:save!)

    reflection = memory.add_reflection(by: writer, body: "I steered.")
    memory.discard!
    sign_in(writer)

    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "everyone" } }

    expect(reflection.reload.kept_as_memory.visibility).to eq("only_me")
  end

  # keep_as_memory! asks the rule again under the reflection's lock, so a change landing first is said plainly.
  it "says so when the reflection stopped being keepable between the page and the keeping" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta, from the bank." } ],
      visibility: "community").tap(&:save!)

    reflection = memory.add_reflection(by: writer, body: "I steered.")
    memory.discard!
    allow_any_instance_of(MemoryResource).to receive(:keep_as_memory!).and_raise(MemoryResource::NotKeepable) # rubocop:disable RSpec/AnyInstance
    sign_in(writer)

    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "only_me" } }

    expect(response).to redirect_to(home_path)
    expect(flash[:alert]).to eq(I18n.t("workspaces.memory_resources.keepings.create.not_keepable"))
  end

  it "isn't offered to a writer whose preset can no longer post, even once the original is gone" do
    community = lakeside
    author = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta, from the bank." } ],
      visibility: "community").tap(&:save!)

    reader = member_in(community)
    memory.add_reflection(by: reader, body: "I steered.")
    community.memberships.find_by!(user: reader).update!(preset: "reader")
    memory.discard!
    sign_in(reader)

    get home_path

    expect(parsed_page.at_css("[data-home-section='keep']")).to be_nil
  end

  it "asks them to wait while a file in their words is still being prepared, then keeps it" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    writer = member_in(community)
    file = uploaded_into(community, by: writer)
    reflection = MemoryResource.create!(memory: memory, contributor: writer, kind: "written_reflection", words: words_with(file))
    memory.discard!
    sign_in(writer)

    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "only_me" } }
    asked_to_wait = flash[:alert]
    finish_preparing(file)
    post workspace_memory_resource_keeping_path(community, reflection), params: { keeping: { visibility: "only_me" } }

    expect(asked_to_wait).to eq(I18n.t("workspaces.memory_resources.keepings.create.files_not_ready"))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memory_resources.keepings.create.kept"))
    expect(Memory.find_by!(author: writer).resources.first.stored_files.sole.copied_from).to eq(file)
  end
end
