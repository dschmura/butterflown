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

      copy = child.copy_for(holder: create(:user), workspace:, by: create(:user))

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

      copy = source.copy_for(holder: create(:user), workspace:, by: create(:user))

      expect(copy.reload).to have_attributes(slot: nil, position: nil, label: nil)
    end
  end

  describe "a recording's cover" do
    def recording_with_cover(shown:, state: "ready")
      recording = create(:stored_file, kind: "audio", state: "ready", holder: create(:user))
      [ recording, recording.children.create!(kind: "image", slot: "cover", state:, uploader: recording.uploader, edits: { "shown" => shown }) ]
    end

    it "is a player's child only once it is ready and its owner shows it" do
      shown, shown_cover = recording_with_cover(shown: true)
      hidden, = recording_with_cover(shown: false)
      preparing, = recording_with_cover(shown: true, state: "processing")

      covers = [ shown, hidden, preparing ].map { it.player_children.cover }

      expect(covers).to eq([ shown_cover, nil, nil ])
    end

    it "is shown and hidden by the recording's owner, every cover the recording holds" do
      recording, cover = recording_with_cover(shown: false)
      newer = recording.children.create!(kind: "image", slot: "cover", state: "processing", uploader: recording.uploader, edits: { "shown" => false })

      recording.show_cover!(true, by: recording.owner)
      shown = [ cover, newer ].map { it.reload.edits }
      recording.show_cover!(false, by: recording.owner)

      expect(shown).to all(eq("shown" => true))
      expect([ cover, newer ].map { it.reload.edits }).to all(eq("shown" => false))
    end

    it "is shown by nobody but the recording's owner, and changes nothing for a recording with no cover" do
      recording, cover = recording_with_cover(shown: false)
      bare = create(:stored_file, kind: "audio", state: "ready", holder: create(:user))

      expect { recording.show_cover!(true, by: create(:user)) }.to raise_error(StoredFile::NotOwner)
      expect { bare.show_cover!(true, by: bare.owner) }.to raise_error(StoredFile::Processing::NotAPick)

      expect(cover.reload.edits).to eq("shown" => false)
    end

    it "changes only a cover's shown edit, keeping one another copy of the cover wrote" do
      recording, cover = recording_with_cover(shown: false)
      other_copy = StoredFile.find(cover.id)
      other_copy.update!(edits: other_copy.edits.merge("poster_pick" => "kept"))

      recording.show_cover!(true, by: recording.owner)

      expect(cover.reload.edits).to eq("shown" => true, "poster_pick" => "kept")
    end

    it "keeps the choice as true or false, never the value it was given" do
      recording, cover = recording_with_cover(shown: false)

      recording.show_cover!("true", by: recording.owner)

      expect(cover.reload.edits).to eq("shown" => false)
    end
  end
end
