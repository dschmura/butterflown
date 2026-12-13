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

    it "releases a parent's children with it" do
      parent = create(:stored_file, holder: create(:user))
      child = create(:stored_file, parent:)

      parent.release!

      expect(StoredFile.exists?(child.id)).to be(false)
    end
  end

  describe "a slot" do
    it "is kept when a waiting file is claimed" do
      stored_file = create(:stored_file, slot: "recording")

      stored_file.claim!(holder: create(:user))

      expect(stored_file.reload).to have_attributes(slot: "recording", state: "processing")
    end

    it "is the one a claim names" do
      stored_file = create(:stored_file)

      stored_file.claim!(holder: create(:user), slot: "recording")

      expect(stored_file.reload.slot).to eq("recording")
    end

    it "goes with a copy, with its position and label" do
      workspace = create(:workspace)
      source = ready_stored_file(workspace:, slot: "photos", position: 2, label: "Front")

      copy = source.copy_for(holder: create(:user), workspace:)

      expect(copy.reload).to have_attributes(slot: "photos", position: 2, label: "Front")
    end
  end
end
