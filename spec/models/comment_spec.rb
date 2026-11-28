require "rails_helper"

RSpec.describe Comment, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 30, anonymous_posting: true) }
  let(:author) { community_member }
  let(:commenter) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let(:reflection) { create(:memory_resource, memory: memory, contributor: commenter) }

  def comment(on: memory, by: commenter, body: "Oh wow, I didn't know that.")
    Comment.create!(commentable: on, author: by, body: body)
  end

  describe "what it goes on" do
    it "goes on a memory or on someone's reflection on it" do
      expect([ comment, comment(on: reflection, by: viewer) ].map(&:memory)).to eq([ memory, memory ])
    end

    it "doesn't go on the author's own resource, which is part of the memory itself" do
      expect { comment(on: memory.resources.first) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "doesn't go on a photo, or on anything that isn't a memory or reflection" do
      photo = build(:memory_resource, memory: memory, contributor: commenter, kind: "photo")
      photo.photo.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "a.png", content_type: "image/png")
      photo.save!

      expect { comment(on: photo) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(Comment.new(commentable: author, author: commenter, body: "x")).not_to be_valid
    end

    it "needs words, up to 2,000 characters, kept encrypted at rest" do
      expect { comment(body: " ") }.to raise_error(ActiveRecord::RecordInvalid)
      expect { comment(body: "x" * 2001) }.to raise_error(ActiveRecord::RecordInvalid)

      record = comment(body: "Do you remember Coach Ellery?")
      raw = Comment.connection.select_value("SELECT body FROM comments WHERE id = #{record.id}")
      expect(raw).not_to include("Ellery")
    end
  end

  describe ".visible_to" do
    it "shows a comment to whoever can see what it is on" do
      on_memory = comment
      on_reflection = comment(on: reflection, by: viewer)

      expect(Comment.visible_to(viewer)).to contain_exactly(on_memory, on_reflection)
    end

    it "hides comments with their memory when it is withdrawn, and brings them back when it is shared again" do
      record = comment
      memory.update!(visibility: "only_me")
      expect(Comment.visible_to(viewer)).to be_empty
      expect(Comment.visible_to(commenter)).to be_empty

      memory.update!(visibility: "community")
      expect(Comment.visible_to(viewer)).to contain_exactly(record)
    end

    it "keeps a comment on a reflection with the memory too, even from the reflection's writer once it is withdrawn" do
      record = comment(on: reflection, by: viewer)
      memory.update!(visibility: "only_me")

      expect(Comment.visible_to(commenter)).not_to include(record)
    end

    it "hides a comment on a reflection the viewer can't see, even on a memory they can" do
      record = comment(on: reflection, by: author)
      reflection.hide_for!(viewer)

      expect(Comment.visible_to(viewer)).not_to include(record)
      expect(Comment.visible_to(author)).to include(record)
    end

    it "keeps a comment hidden while another flag still hides it" do
      record = comment
      admin = community_member(:admin)
      first = Flag.create!(flaggable: record, flagger: viewer, reason: "x")
      second = Flag.create!(flaggable: record, flagger: author, reason: "x")
      [ first, second ].each { |flag| flag.hide_now!(by: admin) }

      first.resolve!("kept", by: admin)

      expect(record.reload).to be_hidden
    end

    it "hides someone's comments from a person they blocked, and collapses them for a person who blocked them" do
      record = comment
      Block.create!(workspace: community, blocker: commenter, blocked: viewer)
      expect(Comment.visible_to(viewer)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: viewer, blocked: commenter)
      expect(Comment.visible_to(viewer)).to contain_exactly(record)
      expect([ record.collapsed_for?(viewer), record.collapsed_for?(author) ]).to eq([ true, false ])
    end

    it "hides the comments of someone removed for cause, unless they are credited anonymously" do
      anonymous = create(:memory, workspace: community, author: commenter, visibility: "community", anonymous: true)
      named = comment
      unnamed = comment(on: anonymous)
      admin = community_member(:admin)
      community.memberships.find_by!(user: commenter).remove_for_cause!(by: admin, reason: "Threats")

      expect(Comment.visible_to(viewer)).to contain_exactly(unnamed)
      expect(Comment.visible_to(viewer)).not_to include(named)
    end

    it "keeps a comment moderation hid out of sight, except its author's" do
      record = comment
      record.hide!

      expect(Comment.visible_to(viewer)).to be_empty
      expect(Comment.visible_to(commenter)).to contain_exactly(record)
    end
  end

  describe "#credit" do
    it "credits the anonymous memory's own author anonymously on it, and everyone else by name" do
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      expect(comment(on: anonymous, by: author).credit).to have_attributes(name: nil, anonymous?: true)
      expect(comment(on: anonymous, by: commenter).credit.name).to eq(commenter.full_name)
    end
  end

  it "goes with its memory, and with a reflection deleted on its own" do
    comment
    comment(on: reflection, by: viewer)

    expect { reflection.destroy! }.to change(described_class, :count).by(-1)
    expect { memory.destroy! }.to change(described_class, :count).by(-1)
  end
end
