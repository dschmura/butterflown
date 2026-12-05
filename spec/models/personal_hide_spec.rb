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

    it "tells nobody: no request, no flag, nothing in any log" do
      [ memory, viewer ]

      expect { memory.hide_for!(viewer) }.not_to(change { [ RemovalRequest.count, Flag.count, ActivityLog.count ] })
    end

    it "does nothing the second time, and a second row for it isn't valid" do
      memory.hide_for!(viewer)

      expect { memory.hide_for!(viewer) }.not_to change(described_class, :count)
      expect(described_class.new(user: viewer, memory: memory)).not_to be_valid
    end

    it "is only for a memory they can see" do
      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")

      expect { private_memory.hide_for!(viewer) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
        expect(error.record.errors.details[:memory]).to eq([ { error: :not_visible } ])
      }
    end

    it "is never for their own memory" do
      expect { memory.hide_for!(author) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
        expect(error.record.errors.details[:memory]).to eq([ { error: :your_own } ])
      }
    end

    it "hides one target, a memory or a resource: the model refuses both or neither" do
      both = described_class.new(user: viewer, memory: memory, memory_resource: resource)
      neither = described_class.new(user: viewer)

      expect([ both, neither ].map { |hide| hide.valid? || hide.errors.details[:base] }).to eq([ [ { error: :one_target } ], [ { error: :one_target } ] ])
    end

    it "hides one target: the database refuses both or neither too" do
      both = described_class.new(user: viewer, memory: memory, memory_resource: resource)
      neither = described_class.new(user: viewer)

      [ both, neither ].each do |hide|
        expect { hide.save!(validate: false) }.to raise_error(ActiveRecord::CheckViolation, /personal_hides_one_target/)
      end
    end

    it "goes with the memory" do
      memory.hide_for!(viewer)

      expect { memory.destroy! }.to change(described_class, :count).by(-1)
    end
  end
end
