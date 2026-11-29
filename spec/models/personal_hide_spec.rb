require "rails_helper"

RSpec.describe PersonalHide, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:viewer) { community_member }
  let(:onlooker) { community_member }
  let(:resource) { create(:memory, workspace: community, author: author, visibility: "community").resources.first }

  describe "hiding a resource for yourself" do
    it "takes it out of your sight at once, and nobody else's" do
      resource.hide_for!(viewer)

      expect(MemoryResource.visible_to(viewer)).not_to include(resource)
      expect(MemoryResource.visible_to(onlooker)).to include(resource)
      expect(MemoryResource.visible_to(author)).to include(resource)
    end

    it "tells nobody: no request, no flag, nothing in any log" do
      [ resource, viewer ]

      expect { resource.hide_for!(viewer) }.not_to(change { [ RemovalRequest.count, Flag.count, ActivityLog.count ] })
    end

    it "is undone whenever they like" do
      resource.hide_for!(viewer)

      resource.show_again_to!(viewer)

      expect(MemoryResource.visible_to(viewer)).to include(resource)
    end

    it "does nothing the second time" do
      resource.hide_for!(viewer)

      expect { resource.hide_for!(viewer) }.not_to change(described_class, :count)
    end

    it "is only for what they can see" do
      private_resource = create(:memory, workspace: community, author: author, visibility: "only_me").resources.first

      expect { private_resource.hide_for!(viewer) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "goes with the resource" do
      resource.hide_for!(viewer)

      expect { resource.memory.destroy! }.to change(described_class, :count).by(-1)
    end
  end

  describe "hiding a whole memory for yourself" do
    let(:memory) { resource.memory }
    let(:reflection) { create(:memory_resource, memory: memory, contributor: onlooker) }
    let(:comment) { Comment.create!(commentable: memory, author: onlooker, body: "I was there too") }
    let(:reply) { Comment.create!(commentable: reflection, author: author, body: "So you were") }

    it "takes the memory, its resources, reflections and comments out of your sight at once, and nobody else's" do
      [ reflection, comment, reply ]
      memory.hide_for!(viewer)

      expect([ Memory.visible_to(viewer), MemoryResource.visible_to(viewer), Comment.visible_to(viewer) ]).to all(be_empty)
      expect(Memory.visible_to(onlooker)).to eq([ memory ])
      expect(MemoryResource.visible_to(onlooker)).to contain_exactly(resource, reflection)
      expect(Comment.visible_to(onlooker)).to contain_exactly(comment, reply)
    end

    it "keeps hiding what is added to it later" do
      memory.hide_for!(viewer)
      [ reflection, comment, reply ]

      expect([ MemoryResource.visible_to(viewer), Comment.visible_to(viewer) ]).to all(be_empty)
    end

    it "leaves it out of their browsing, mentions and tags" do
      tag = Tag.for("Graduation", community: community)
      Tagging.create!(taggable: memory, tag: tag, added_by: author)
      memory.hide_for!(viewer)

      expect([ Memory.browse_for(viewer, tags: [ tag ]), Tagging.visible_to(viewer), Mention.visible_to(viewer) ]).to all(be_empty)
      expect(Memory.browse_for(onlooker, tags: [ tag ])).to eq([ memory ])
    end

    it "tells nobody: no request, no flag, nothing in any log" do
      [ memory, viewer ]

      expect { memory.hide_for!(viewer) }.not_to(change { [ RemovalRequest.count, Flag.count, ActivityLog.count ] })
    end

    it "is listed for them alone, to take off whenever they like" do
      memory.hide_for!(viewer)

      expect([ Memory.hidden_for(viewer), Memory.hidden_for(onlooker) ]).to eq([ [ memory ], [] ])

      memory.show_again_to!(viewer)

      expect(Memory.visible_to(viewer)).to eq([ memory ])
      expect(Memory.hidden_for(viewer)).to be_empty
    end

    it "takes off only itself: a resource hidden on its own before stays hidden" do
      resource.hide_for!(viewer)
      memory.hide_for!(viewer)

      memory.show_again_to!(viewer)

      expect(MemoryResource.visible_to(viewer)).to be_empty
      expect(Memory.visible_to(viewer)).to eq([ memory ])
    end

    it "does nothing the second time, and a second row for it isn't valid" do
      memory.hide_for!(viewer)

      expect { memory.hide_for!(viewer) }.not_to change(described_class, :count)
      expect(described_class.new(user: viewer, memory: memory)).not_to be_valid
    end

    it "still lets them hide one of its resources, or ask for it to be removed, as what they hid still counts for that" do
      memory.hide_for!(viewer)

      expect(MemoryResource.visible_to(viewer, counting_hidden_for_me: true)).to eq([ resource ])
      expect { resource.hide_for!(viewer) }.to change(described_class, :count).by(1)
      expect(RemovalRequest.create!(memory_resource: resource, requester: viewer, recipients: "admins", reason: "x")).to be_persisted
    end

    it "is only for a memory they can see, and never their own" do
      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")

      expect { private_memory.hide_for!(viewer) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { memory.hide_for!(author) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "never tells anyone else: a mention of them is judged on what they could see without it" do
      memory.hide_for!(viewer)
      Current.workspace = community
      mention = Mention.new(memory_resource: resource, mentioned_user: viewer, mentioned_by: onlooker)

      expect(MentionPolicy.new(onlooker, mention).create?).to be(true)
    ensure
      Current.workspace = nil
    end

    it "hides one target: a memory or a resource, never both or neither" do
      both = described_class.new(user: viewer, memory: memory, memory_resource: resource)
      neither = described_class.new(user: viewer)

      expect([ both.valid?, neither.valid? ]).to eq([ false, false ])
      expect { both.save!(validate: false) }.to raise_error(ActiveRecord::StatementInvalid)
    end

    it "goes with the memory" do
      memory.hide_for!(viewer)

      expect { memory.destroy! }.to change(described_class, :count).by(-1)
    end
  end
end
