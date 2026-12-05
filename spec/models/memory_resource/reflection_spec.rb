require "rails_helper"

RSpec.describe MemoryResource, "as a reflection", type: :model, community_members: true do
  # A shared memory with someone else's reflection on it. `own` is the memory's own resource, which the factory
  # makes for its author.
  def reflected
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    writer = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
    { community:, author:, writer:, viewer:, memory:, own: memory.resources.first, reflection: }
  end

  it "is someone else's written reflection on the memory, not the author's own resource" do
    reflected => { own:, reflection: }

    expect([ reflection.reflection?, own.reflection? ]).to eq([ true, false ])
  end

  describe "Memory#add_reflection" do
    it "adds a reflection credited to its writer, returned persisted or with its errors" do
      reflected => { writer:, viewer:, memory:, reflection: }

      expect(reflection).to have_attributes(persisted?: true, contributor: writer, kind: "written_reflection", memory: memory)
      expect(memory.add_reflection(by: viewer, body: " ")).not_to be_persisted
    end
  end

  describe "when the author withdraws the memory" do
    def withdrawn = reflected.tap { |cast| cast[:memory].update!(visibility: "only_me") }

    it "stays with its writer, who keeps their own words but not the original" do
      withdrawn => { writer:, memory:, reflection: }

      expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
      expect(Memory.visible_to(writer)).not_to include(memory)
      expect(reflection.original_withdrawn_for?(writer)).to be(true)
      expect(reflection.original_for(writer)).to be_nil
    end

    it "goes from everyone else, the memory's own resources with it" do
      withdrawn => { author:, viewer:, own:, reflection: }

      expect(MemoryResource.visible_to(viewer)).to be_empty
      expect(MemoryResource.visible_to(author)).to contain_exactly(own, reflection)
    end

    it "comes back with the memory when it is shared again" do
      withdrawn => { writer:, viewer:, memory:, own:, reflection: }

      memory.update!(visibility: "community")

      expect(MemoryResource.visible_to(viewer)).to contain_exactly(own, reflection)
      expect(reflection.original_for(writer)).to eq(memory)
    end
  end

  it "stays with its writer when the author deletes the memory, as in a withdrawal" do
    reflected => { writer:, viewer:, memory:, reflection: }

    memory.discard!

    expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
    expect(MemoryResource.visible_to(viewer)).to be_empty
  end

  it "keeps the writer's words, not a photo they added" do
    reflected => { writer:, memory:, reflection: }
    photo = build(:memory_resource, memory: memory, contributor: writer, kind: "photo", alt_text: "A stage")
    photo.photo.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "a.png", content_type: "image/png")
    photo.save!
    memory.update!(visibility: "only_me")

    expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
  end

  it "stays with its writer when the author blocks them later, without the original" do
    reflected => { community:, author:, writer:, reflection: }

    Block.create!(workspace: community, blocker: author, blocked: writer)

    expect(MemoryResource.visible_to(writer)).to contain_exactly(reflection)
    expect(reflection.original_for(writer)).to be_nil
  end

  it "stays in its writer's sight when moderation hides it, as anything does for whoever wrote it" do
    reflected => { writer:, viewer:, own:, reflection: }

    reflection.hide!

    expect(MemoryResource.visible_to(writer)).to contain_exactly(own, reflection)
    expect(MemoryResource.visible_to(viewer)).to contain_exactly(own)
  end

  it "stays with its writer only while they are a member, in a community still open" do
    reflected => { community:, writer:, memory: }

    memory.update!(visibility: "only_me")
    community.memberships.find_by!(user: writer).leave!

    expect(MemoryResource.visible_to(writer)).to be_empty
  end

  describe "when its writer is removed for cause" do
    def writer_removed
      reflected.tap do |cast|
        admin = member_in(cast[:community], :admin)
        cast[:community].memberships.find_by!(user: cast[:writer]).remove_for_cause!(by: admin, reason: "Threats")
      end
    end

    it "is hidden from everyone else, like their memories" do
      writer_removed => { viewer:, own: }

      expect(MemoryResource.visible_to(viewer)).to contain_exactly(own)
    end

    it "stays on the writer's own exit page for 90 days, with nobody else's" do
      writer_removed => { writer:, reflection: }

      expect(MemoryResource.on_exit_page_of(writer)).to contain_exactly(reflection)
      expect(MemoryResource.on_exit_page_of(writer, now: 91.days.from_now)).to be_empty
    end
  end

  it "is on its writer's exit page once they leave, too, and never on another former member's" do
    reflected => { community:, writer:, viewer:, memory:, reflection: }
    other_writer = member_in(community)
    theirs = memory.add_reflection(by: other_writer, body: "I ran the lights")

    [ writer, other_writer ].each { |user| community.memberships.find_by!(user: user).leave! }

    expect(MemoryResource.on_exit_page_of(writer)).to contain_exactly(reflection)
    expect(MemoryResource.on_exit_page_of(other_writer)).to contain_exactly(theirs)
    expect(MemoryResource.on_exit_page_of(viewer)).to be_empty
  end

  it "keeps in sight the resources of an anonymous memory whose author is removed for cause, as the memory stays" do
    reflected => { community:, author:, viewer: }
    admin = member_in(community, :admin)
    community.update!(anonymous_posting: true)
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

    community.memberships.find_by!(user: author).remove_for_cause!(by: admin, reason: "Threats")

    expect(MemoryResource.visible_to(viewer)).to contain_exactly(*anonymous.resources)
  end

  describe ".reflections_for" do
    # A second shared memory by the same author, which the same writer reflected on too.
    def two_reflections
      reflected.tap do |cast|
        other_memory = create(:memory, workspace: cast[:community], author: cast[:author], visibility: "community")
        cast.merge!(other_memory:, other_reflection: other_memory.add_reflection(by: cast[:writer], body: "I sold tickets"))
      end
    end

    it "finds reflections as items of their own, and never the memories' own resources" do
      two_reflections => { viewer:, reflection:, other_reflection: }

      expect(MemoryResource.reflections_for(viewer)).to contain_exactly(reflection, other_reflection)
    end

    it "finds them by tag and by person on the reflection itself" do
      two_reflections => { community:, writer:, viewer:, reflection:, other_reflection: }
      cleo = member_in(community, mention_setting: "okay")

      reflection.tag_with("Pit Band", by: writer)
      other_reflection.mention(person: cleo, by: writer)
      pit_band = Tag.find_by!(normalized_name: "pit band")

      expect(MemoryResource.reflections_for(viewer, tags: [ pit_band ])).to contain_exactly(reflection)
      expect(MemoryResource.reflections_for(viewer, mentioning: cleo)).to contain_exactly(other_reflection)
    end

    it "is never wider than the memory each is on" do
      two_reflections => { viewer:, reflection:, other_memory: }

      other_memory.update!(visibility: "only_me")

      expect(MemoryResource.reflections_for(viewer)).to contain_exactly(reflection)
    end

    it "leaves out a memory whose author blocked the viewer, one they hid for themselves, and one they asked away" do
      two_reflections => { community:, author:, writer:, viewer:, reflection:, other_reflection: }
      blocked_out = create(:memory, workspace: community, author: member_in(community), visibility: "community")
      blocked_out.add_reflection(by: writer, body: "x")
      Block.create!(workspace: community, blocker: blocked_out.author, blocked: viewer)
      reflection.hide_for!(viewer)
      RemovalRequest.create!(memory_resource: other_reflection, requester: viewer, recipients: "admins", reason: "x")
      control = create(:memory, workspace: community, author: author, visibility: "community").add_reflection(by: writer, body: "x")

      expect(MemoryResource.reflections_for(viewer)).to contain_exactly(control)
    end
  end
end
