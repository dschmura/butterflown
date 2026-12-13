require "rails_helper"

RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  describe "#parent" do
    it "gives a child its parent's holder" do
      holder = create(:user)
      parent = create(:stored_file, holder:)

      child = create(:stored_file, parent:)

      expect(child.reload).to have_attributes(parent:, holder:)
      expect(parent.children).to eq([ child ])
    end

    it "refuses a child held by anyone but its parent's holder" do
      parent = create(:stored_file, holder: create(:user))

      expect { create(:stored_file, parent:, holder: create(:user)) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "shows a child to whoever its parent's holder shows the parent to" do
      holder = create(:user)
      child = create(:stored_file, parent: create(:stored_file, holder:))

      expect(child.visible_to?(holder)).to be(true)
      expect(child.visible_to?(child.uploader)).to be(false)
    end

    it "answers a child's owner and original as its parent's holder answers them for the parent" do
      workspace = create(:workspace)
      parent = create(:stored_file, holder: workspace, workspace:)
      child = create(:stored_file, parent:, workspace:)

      expect(child.owner).to eq(parent.uploader)
      expect(child.original_for?(parent.uploader)).to be(true)
      expect(child.original_for?(child.uploader)).to be(false)
    end

    it "refuses a parent that is itself a child" do
      parent = create(:stored_file, parent: create(:stored_file, holder: create(:user)))

      expect { create(:stored_file, parent:) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "refuses a parent that already has children becoming a child itself" do
      holder = create(:user)
      recording = create(:stored_file, holder:)
      create(:stored_file, parent: recording)
      other = create(:stored_file, holder:)

      expect { recording.update!(parent: other) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "refuses a file as its own parent" do
      stored_file = create(:stored_file, holder: create(:user))

      expect { stored_file.update!(parent_id: stored_file.id) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "is never claimed apart from its parent, so no other holder can take it" do
      child = create(:stored_file, parent: create(:stored_file))

      expect { child.claim!(holder: create(:user)) }.to raise_error(StoredFile::Holding::NotClaimable)
      expect(child.reload.holder).to be_nil
    end

    it "is not carried by a copy, which another holder holds" do
      workspace = create(:workspace)
      holder = create(:user)
      child = ready_stored_file(workspace:, parent: create(:stored_file, holder:, workspace:))

      copy = child.copy_for(holder: create(:user), workspace:)

      expect(copy.reload.parent).to be_nil
    end

    it "leaves a file with no parent answered about itself, as an existing holder always answered" do
      user = create(:user)
      stored_file = create(:stored_file, holder: user, uploader: user)

      expect(stored_file).to have_attributes(owner: user, parent: nil)
      expect(stored_file.visible_to?(user)).to be(true)
      expect(stored_file.visible_to?(create(:user))).to be(false)
    end

    it "releases a parent's children with it" do
      parent = create(:stored_file, holder: create(:user))
      child = create(:stored_file, parent:)

      parent.release!

      expect(StoredFile.exists?(child.id)).to be(false)
    end
  end

  describe "a slot" do
    it "is never claimed into, so a claim cannot skip the slot's kind check" do
      stored_file = create(:stored_file, slot: "recording")

      expect { stored_file.claim!(holder: create(:user)) }.to raise_error(StoredFile::Holding::NotClaimable)
      expect(stored_file.reload).to have_attributes(holder: nil, state: "waiting")
    end

    it "stays with its holder: a copy for another holder has no slot, position or label" do
      workspace = create(:workspace)
      source = ready_stored_file(workspace:, slot: "photos", position: 2, label: "Front")

      copy = source.copy_for(holder: create(:user), workspace:)

      expect(copy.reload).to have_attributes(slot: nil, position: nil, label: nil)
    end
  end
end
