require "rails_helper"

RSpec.describe MemoryPolicy do
  let(:workspace) { create(:workspace).tap { |w| Current.workspace = w } }

  after { Current.workspace = nil }

  def member(*traits, **attrs)
    create(:membership, *traits, workspace: workspace, **attrs).user
  end

  def policy(user, memory = workspace.memories.build)
    described_class.new(user, memory)
  end

  describe "#index?" do
    it "lets every current member, guests and readers included, open the community's memories" do
      [ member(preset: "reader"), member(:viewer), member(:admin) ].each do |user|
        expect(described_class.new(user, Memory).index?).to be true
      end
    end

    it "refuses someone who left and a stranger" do
      [ member(:deactivated), create(:user) ].each do |user|
        expect(described_class.new(user, Memory).index?).to be false
      end
    end
  end

  describe "#create?" do
    it "lets contributors, admins and the owner post" do
      [ member(preset: "contributor"), member(:admin), member(:owner) ].each do |user|
        expect(policy(user).create?).to be true
      end
    end

    it "refuses participants, readers, guests and people who have left" do
      [ member(preset: "participant"), member(preset: "reader"), member(:viewer), member(:deactivated) ].each do |user|
        expect(policy(user).create?).to be false
      end
    end

    it "refuses a stranger to the community" do
      expect(policy(create(:user)).create?).to be false
    end

    it "refuses everyone in an archived, suspended or deleted community" do
      owner = member(:owner)

      %i[archived_at suspended_at discarded_at].each do |column|
        workspace.update_columns(archived_at: nil, suspended_at: nil, discarded_at: nil, column => Time.current)

        expect(policy(owner).create?).to be(false), column.to_s
      end
    end
  end

  describe "#update? and #destroy?" do
    let(:author) { member }
    let(:memory) { create(:memory, workspace: workspace, author: author) }

    it "lets the author change or delete their memory" do
      expect(policy(author, memory)).to have_attributes(update?: true, destroy?: true)
    end

    it "refuses an admin or the owner, who don't own it" do
      [ member(:admin), member(:owner) ].each do |user|
        expect(policy(user, memory)).to have_attributes(update?: false, destroy?: false)
      end
    end

    {
      "when the author left, and now reaches it from outside the community" => ->(membership, _) { membership.leave! },
      "when an admin removed the author, who now reaches it from outside the community" =>
        ->(membership, admin) { membership.deactivate!(removed_by: admin) }
    }.each do |description, departure|
      context description do
        before do
          memory
          departure.call(workspace.memberships.find_by(user: author), member(:admin))
          Current.workspace = nil
        end

        it "lets them delete it from their exit page, but not change it" do
          travel(89.days) { expect(policy(author, memory)).to have_attributes(update?: false, destroy?: true) }
        end

        it "stops once the 90 days are up" do
          travel(91.days) { expect(policy(author, memory).destroy?).to be(false) }
        end
      end
    end

    context "when an admin has removed the author for cause" do
      before do
        memory
        workspace.memberships.find_by(user: author).remove_for_cause!(by: member(:admin), reason: "Threats in reflections")
      end

      it "doesn't let them delete it, even from their exit page" do
        Current.workspace = nil

        expect(policy(author, memory).destroy?).to be(false)
      end

      it "lets an admin delete it, and nobody else" do
        expect(policy(member(:admin), memory).destroy?).to be(true)
        expect(policy(member, memory).destroy?).to be(false)
      end

      it "doesn't let an admin delete an anonymous one, which would point at its author" do
        memory.update_column(:anonymous, true)

        expect(policy(member(:admin), memory).destroy?).to be(false)
      end
    end

    it "doesn't let an admin delete the memory of someone who simply left" do
      memory
      workspace.memberships.find_by(user: author).leave!

      expect(policy(member(:admin), memory).destroy?).to be(false)
    end

    it "refuses the author from inside a different community" do
      memory
      Current.workspace = create(:workspace)

      expect(policy(author, memory)).to have_attributes(update?: false, destroy?: false)
    end
  end

  describe "#reveal_author?" do
    let(:workspace) { create(:workspace, anonymous_posting: true).tap { |w| Current.workspace = w } }
    let(:author) { member }
    let(:flagger) { member }
    let(:anonymous) { create(:memory, workspace: workspace, author: author, visibility: "community", anonymous: true) }

    it "lets an admin reveal only while an open flag or request on the memory reaches them" do
      admin = member(:admin)
      expect(policy(admin, anonymous).reveal_author?).to be(false)

      flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "x")
      expect(policy(admin, anonymous).reveal_author?).to be(true)

      flag.resolve!("kept", by: admin)
      expect(policy(admin, anonymous).reveal_author?).to be(false)
    end

    it "refuses an admin the item is routed away from, and the admin who wrote it" do
      blocked = member(:admin)
      clear = member(:admin)
      Block.create!(workspace: workspace, blocker: author, blocked: blocked)
      Flag.create!(flaggable: anonymous, flagger: flagger, reason: "x")
      theirs = create(:memory, workspace: workspace, author: clear, visibility: "community", anonymous: true)
      Flag.create!(flaggable: theirs, flagger: flagger, reason: "x")

      expect([ policy(blocked, anonymous), policy(clear, anonymous), policy(clear, theirs) ].map(&:reveal_author?))
        .to eq([ false, true, false ])
    end

    it "refuses a member, and a memory with its author's name on it" do
      named = create(:memory, workspace: workspace, author: author, visibility: "community")
      Flag.create!(flaggable: named, flagger: flagger, reason: "x")
      Flag.create!(flaggable: anonymous, flagger: flagger, reason: "x")

      expect([ policy(member, anonymous), policy(member(:admin), named) ].map(&:reveal_author?)).to eq([ false, false ])
    end
  end
end
