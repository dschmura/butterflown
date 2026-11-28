require "rails_helper"

RSpec.describe PersonalHide, type: :model do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { create(:membership, workspace: community).user }
  let(:viewer) { create(:membership, workspace: community).user }
  let(:onlooker) { create(:membership, workspace: community).user }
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
end
