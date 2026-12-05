require "rails_helper"

RSpec.describe MemoryPolicy do
  after { Current.workspace = nil }

  def member(*traits, workspace:, **attrs)
    create(:membership, *traits, workspace: workspace, **attrs).user
  end

  def policy(user, memory)
    described_class.new(user, memory)
  end

  describe "#index?" do
    it "lets every current member, guests and readers included, open the community's memories" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }

      [ member(preset: "reader", workspace:), member(:viewer, workspace:), member(:admin, workspace:) ].each do |user|
        expect(described_class.new(user, Memory).index?).to be true
      end
    end

    it "refuses someone who left and a stranger" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }

      [ member(:deactivated, workspace:), create(:user) ].each do |user|
        expect(described_class.new(user, Memory).index?).to be false
      end
    end
  end

  describe "#create?" do
    it "lets contributors, admins and the owner post" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }

      [ member(preset: "contributor", workspace:), member(:admin, workspace:), member(:owner, workspace:) ].each do |user|
        expect(policy(user, workspace.memories.build).create?).to be true
      end
    end

    it "refuses participants, readers, guests and people who have left" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }

      [ member(preset: "participant", workspace:), member(preset: "reader", workspace:), member(:viewer, workspace:), member(:deactivated, workspace:) ].each do |user|
        expect(policy(user, workspace.memories.build).create?).to be false
      end
    end

    it "refuses a stranger to the community" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }

      expect(policy(create(:user), workspace.memories.build).create?).to be false
    end

    it "refuses everyone in an archived, suspended or deleted community" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }

      owner = member(:owner, workspace:)

      %i[archived_at suspended_at discarded_at].each do |column|
        workspace.update_columns(archived_at: nil, suspended_at: nil, discarded_at: nil, column => Time.current)

        expect(policy(owner, workspace.memories.build).create?).to be(false), column.to_s
      end
    end
  end

  describe "#update? and #destroy?" do
    it "lets the author change or delete their memory" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }
      author = member(workspace:)
      memory = create(:memory, workspace: workspace, author: author)

      expect(policy(author, memory)).to have_attributes(update?: true, destroy?: true)
    end

    it "refuses an admin or the owner, who don't own it" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }
      author = member(workspace:)
      memory = create(:memory, workspace: workspace, author: author)

      [ member(:admin, workspace:), member(:owner, workspace:) ].each do |user|
        expect(policy(user, memory)).to have_attributes(update?: false, destroy?: false)
      end
    end

    {
      "when the author left, and now reaches it from outside the community" => ->(membership, _) { membership.leave! },
      "when an admin removed the author, who now reaches it from outside the community" =>
        ->(membership, admin) { membership.deactivate!(removed_by: admin) }
    }.each do |description, departure|
      context description do
        it "lets them delete it from their exit page, but not change it" do
          workspace = create(:workspace).tap { |w| Current.workspace = w }
          author = member(workspace:)
          memory = create(:memory, workspace: workspace, author: author)
          memory
          departure.call(workspace.memberships.find_by(user: author), member(:admin, workspace:))
          Current.workspace = nil

          travel(89.days) { expect(policy(author, memory)).to have_attributes(update?: false, destroy?: true) }
        end

        it "stops once the 90 days are up" do
          workspace = create(:workspace).tap { |w| Current.workspace = w }
          author = member(workspace:)
          memory = create(:memory, workspace: workspace, author: author)
          memory
          departure.call(workspace.memberships.find_by(user: author), member(:admin, workspace:))
          Current.workspace = nil

          travel(91.days) { expect(policy(author, memory).destroy?).to be(false) }
        end
      end
    end

    context "when an admin has removed the author for cause" do
      it "doesn't let them delete it, even from their exit page" do
        workspace = create(:workspace).tap { |w| Current.workspace = w }
        author = member(workspace:)
        memory = create(:memory, workspace: workspace, author: author)
        memory
        workspace.memberships.find_by(user: author).remove_for_cause!(by: member(:admin, workspace:), reason: "Threats in reflections")

        Current.workspace = nil

        expect(policy(author, memory).destroy?).to be(false)
      end

      it "lets an admin delete it, and nobody else" do
        workspace = create(:workspace).tap { |w| Current.workspace = w }
        author = member(workspace:)
        memory = create(:memory, workspace: workspace, author: author)
        memory
        workspace.memberships.find_by(user: author).remove_for_cause!(by: member(:admin, workspace:), reason: "Threats in reflections")

        expect(policy(member(:admin, workspace:), memory).destroy?).to be(true)
        expect(policy(member(workspace:), memory).destroy?).to be(false)
      end

      it "doesn't let an admin delete an anonymous one, which would point at its author" do
        workspace = create(:workspace).tap { |w| Current.workspace = w }
        author = member(workspace:)
        memory = create(:memory, workspace: workspace, author: author)
        memory
        workspace.memberships.find_by(user: author).remove_for_cause!(by: member(:admin, workspace:), reason: "Threats in reflections")

        memory.update_column(:anonymous, true)

        expect(policy(member(:admin, workspace:), memory).destroy?).to be(false)
      end
    end

    it "doesn't let an admin delete the memory of someone who simply left" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }
      author = member(workspace:)
      memory = create(:memory, workspace: workspace, author: author)

      memory
      workspace.memberships.find_by(user: author).leave!

      expect(policy(member(:admin, workspace:), memory).destroy?).to be(false)
    end

    it "refuses the author from inside a different community" do
      workspace = create(:workspace).tap { |w| Current.workspace = w }
      author = member(workspace:)
      memory = create(:memory, workspace: workspace, author: author)

      memory
      Current.workspace = create(:workspace)

      expect(policy(author, memory)).to have_attributes(update?: false, destroy?: false)
    end
  end

  describe "#reveal_author?" do
    it "lets an admin reveal only while an open flag or request on the memory reaches them" do
      workspace = create(:workspace, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = member(workspace:)
      flagger = member(workspace:)
      anonymous = create(:memory, workspace: workspace, author: author, visibility: "community", anonymous: true)

      admin = member(:admin, workspace:)
      expect(policy(admin, anonymous).reveal_author?).to be(false)

      flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "x")
      expect(policy(admin, anonymous).reveal_author?).to be(true)

      flag.resolve!("kept", by: admin)
      expect(policy(admin, anonymous).reveal_author?).to be(false)
    end

    it "refuses an admin the item is routed away from, and the admin who wrote it" do
      workspace = create(:workspace, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = member(workspace:)
      flagger = member(workspace:)
      anonymous = create(:memory, workspace: workspace, author: author, visibility: "community", anonymous: true)

      blocked = member(:admin, workspace:)
      clear = member(:admin, workspace:)
      Block.create!(workspace: workspace, blocker: author, blocked: blocked)
      Flag.create!(flaggable: anonymous, flagger: flagger, reason: "x")
      theirs = create(:memory, workspace: workspace, author: clear, visibility: "community", anonymous: true)
      Flag.create!(flaggable: theirs, flagger: flagger, reason: "x")

      expect([ policy(blocked, anonymous), policy(clear, anonymous), policy(clear, theirs) ].map(&:reveal_author?))
        .to eq([ false, true, false ])
    end

    it "refuses a member, and a memory with its author's name on it" do
      workspace = create(:workspace, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = member(workspace:)
      flagger = member(workspace:)
      anonymous = create(:memory, workspace: workspace, author: author, visibility: "community", anonymous: true)

      named = create(:memory, workspace: workspace, author: author, visibility: "community")
      Flag.create!(flaggable: named, flagger: flagger, reason: "x")
      Flag.create!(flaggable: anonymous, flagger: flagger, reason: "x")

      expect([ policy(member(workspace:), anonymous), policy(member(:admin, workspace:), named) ].map(&:reveal_author?)).to eq([ false, false ])
    end
  end
end
