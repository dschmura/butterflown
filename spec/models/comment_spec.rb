require "rails_helper"

RSpec.describe Comment, type: :model, community_members: true do
  def comment(on:, by:, body: "Oh wow, I didn't know that.")
    Comment.create!(commentable: on, author: by, body: body)
  end

  # A comment on another memory, which every example below expects the viewer to keep seeing.
  def control_in(community)
    comment(on: create(:memory, workspace: community, author: member_in(community), visibility: "community"), by: member_in(community))
  end

  describe "what it goes on" do
    it "goes on a memory or on someone's reflection on it" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = create(:memory_resource, memory: memory, contributor: commenter)

      expect([ comment(on: memory, by: commenter), comment(on: reflection, by: viewer) ].map(&:memory)).to eq([ memory, memory ])
    end

    it "doesn't go on the author's own resource, which is part of the memory itself" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { comment(on: memory.resources.first, by: commenter) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "doesn't go on a photo, or on anything that isn't a memory or reflection" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      photo = build(:memory_resource, memory: memory, contributor: commenter, kind: "photo", alt_text: "A stage")
      photo.photo.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "a.png", content_type: "image/png")
      photo.save!

      expect { comment(on: photo, by: commenter) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(Comment.new(commentable: author, author: commenter, body: "x")).not_to be_valid
    end

    it "takes its memory from what it is on, whatever memory it was given" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = create(:memory_resource, memory: memory, contributor: commenter)

      other = create(:memory, workspace: community, author: author, visibility: "community")

      expect(Comment.create!(commentable: reflection, author: viewer, body: "x", memory: other).memory).to eq(memory)
    end

    it "needs words, up to 2,000 characters, kept encrypted at rest" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect { comment(body: " ", on: memory, by: commenter) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { comment(body: "x" * 2001, on: memory, by: commenter) }.to raise_error(ActiveRecord::RecordInvalid)

      record = comment(body: "Do you remember Coach Ellery?", on: memory, by: commenter)
      raw = Comment.connection.select_value(Comment.sanitize_sql([ "SELECT body FROM action_text_rich_texts WHERE record_type = 'Comment' AND record_id = ?", record.id ]))
      expect(raw).not_to include("Ellery")
    end

    it "is refused while moderation has the whole memory hidden, and taken again once it doesn't" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      admin = member_in(community, :admin)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      flag = Flag.create!(flaggable: memory, flagger: viewer, reason: "x").tap { |record| record.hide_now!(by: admin) }

      expect { comment(on: memory, by: commenter) }.to raise_error(ActiveRecord::RecordInvalid, /hidden/i)

      flag.resolve!("kept", by: admin)
      expect(comment(on: memory, by: commenter)).to be_persisted
    end
  end

  describe ".visible_to" do
    it "shows a comment to whoever can see what it is on" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = create(:memory_resource, memory: memory, contributor: commenter)

      on_memory = comment(on: memory, by: commenter)
      on_reflection = comment(on: reflection, by: viewer)

      expect(Comment.visible_to(viewer)).to contain_exactly(on_memory, on_reflection)
    end

    it "hides comments with their memory when it is withdrawn, and brings them back when it is shared again" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      record = comment(on: memory, by: commenter)
      control = control_in(community)
      memory.update!(visibility: "only_me")
      expect(Comment.visible_to(viewer)).to contain_exactly(control)
      expect(Comment.visible_to(commenter)).to contain_exactly(control)

      memory.update!(visibility: "community")
      expect(Comment.visible_to(viewer)).to contain_exactly(record, control)
    end

    it "keeps a comment on a reflection with the memory, even from the reflection's writer once it is withdrawn" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      reflection = create(:memory_resource, memory: memory, contributor: commenter)

      comment(on: reflection, by: viewer)
      control = control_in(community)
      memory.update!(visibility: "only_me")

      expect(Comment.visible_to(commenter)).to contain_exactly(control)
    end

    it "hides every comment under a memory whose author blocked the viewer" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      comment(on: memory, by: commenter)
      control = control_in(community)
      Block.create!(workspace: community, blocker: author, blocked: viewer)

      expect(Comment.visible_to(viewer)).to contain_exactly(control)
    end

    it "hides comments on a reflection the viewer hid for themselves, asked away, or moderation hid" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      hidden_for_me = create(:memory_resource, memory: memory, contributor: member_in(community))
      asked_away = create(:memory_resource, memory: memory, contributor: member_in(community))
      moderated = create(:memory_resource, memory: memory, contributor: member_in(community))
      [ hidden_for_me, asked_away, moderated ].each { |resource| comment(on: resource, by: author) }
      on_memory = comment(on: memory, by: commenter)
      control = control_in(community)
      hidden_for_me.hide_for!(viewer)
      RemovalRequest.create!(memory_resource: asked_away, requester: viewer, recipients: "admins", reason: "x")
      moderated.hide!

      expect(Comment.visible_to(viewer)).to contain_exactly(on_memory, control)
    end

    it "hides every comment in a suspended community" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      comment(on: memory, by: commenter)
      elsewhere = create(:workspace, max_members: 20)
      create(:membership, workspace: elsewhere, user: viewer)
      kept = Comment.create!(commentable: create(:memory, workspace: elsewhere, author: viewer, visibility: "community"), author: viewer, body: "x")
      community.update_column(:suspended_at, Time.current)

      expect(Comment.visible_to(viewer)).to contain_exactly(kept)
    end

    it "hides someone's comments from a person they blocked, and collapses them for a person who blocked them" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      record = comment(on: memory, by: commenter)
      control = control_in(community)
      Block.create!(workspace: community, blocker: commenter, blocked: viewer)
      expect(Comment.visible_to(viewer)).to contain_exactly(control)

      Block.delete_all
      Block.create!(workspace: community, blocker: viewer, blocked: commenter)
      expect(Comment.visible_to(viewer)).to contain_exactly(record, control)
      expect([ record.collapsed_for?(viewer), record.collapsed_for?(author) ]).to eq([ true, false ])
    end

    it "keeps a comment moderation hid out of sight, except its writer's" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      record = comment(on: memory, by: commenter)
      control = control_in(community)
      record.hide!

      expect(Comment.visible_to(viewer)).to contain_exactly(control)
      expect(Comment.visible_to(commenter)).to contain_exactly(record, control)
    end
  end

  describe "on an anonymous memory" do
    it "credits the memory's own author anonymously, on the memory or a reflection on it, and everyone else by name" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      commenter = member_in(community)
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      under_reflection = create(:memory_resource, memory: anonymous, contributor: commenter)

      expect(comment(on: anonymous, by: author).credit).to have_attributes(name: nil, anonymous?: true)
      expect(comment(on: under_reflection, by: author).credit).to have_attributes(name: nil, anonymous?: true)
      expect(comment(on: anonymous, by: commenter).credit.name).to eq(commenter.full_name)
    end

    it "never collapses the author's comment for someone who blocked them, which would say who wrote it" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      by_author = comment(on: anonymous, by: author)
      Block.create!(workspace: community, blocker: viewer, blocked: author)

      expect(by_author.collapsed_for?(viewer)).to be(false)
      expect(Comment.visible_to(viewer)).to contain_exactly(by_author)
    end

    it "keeps the author's comments in sight when they are removed for cause, and hides their named ones" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      author = member_in(community)
      viewer = member_in(community)
      admin = member_in(community, :admin)
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      unnamed = comment(on: anonymous, by: author)
      named = comment(on: create(:memory, workspace: community, author: viewer, visibility: "community"), by: author)
      community.memberships.find_by!(user: author).remove_for_cause!(by: admin, reason: "Threats")

      expect(Comment.visible_to(viewer)).to contain_exactly(unnamed)
      expect(named).to be_persisted
    end
  end

  describe "when its writer goes" do
    it "stays, credited by name to a former member when they leave" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      record = comment(on: memory, by: commenter)
      community.memberships.find_by!(user: commenter).leave!

      expect(Comment.visible_to(viewer)).to contain_exactly(record)
      expect(record.reload.credit).to have_attributes(name: commenter.full_name, former_member?: true)
    end

    it "stays without their name when they leave and remove it" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      record = comment(on: memory, by: commenter)
      community.memberships.find_by!(user: commenter).leave!(remove_name: true)

      expect(record.reload.credit).to have_attributes(name: nil, former_member?: true)
    end

    it "stays with the tombstone's credit when they delete their account" do
      community = create(:workspace, max_members: 30)
      author = member_in(community)
      commenter = member_in(community)
      viewer = member_in(community)
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      record = comment(on: memory, by: commenter)
      commenter.request_deletion!(remove_name: true)
      commenter.complete_deletion!(now: 31.days.from_now)

      expect(Comment.visible_to(viewer)).to contain_exactly(record)
      expect(record.reload.credit).to have_attributes(name: nil, former_member?: true)
    end
  end

  it "goes with its memory, and with a reflection deleted on its own" do
    community = create(:workspace, max_members: 30)
    author = member_in(community)
    commenter = member_in(community)
    viewer = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    reflection = create(:memory_resource, memory: memory, contributor: commenter)

    comment(on: memory, by: commenter)
    comment(on: reflection, by: viewer)

    expect { reflection.destroy! }.to change(described_class, :count).by(-1)
    expect { memory.destroy! }.to change(described_class, :count).by(-1)
  end
end
