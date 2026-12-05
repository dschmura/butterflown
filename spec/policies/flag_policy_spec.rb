require "rails_helper"

RSpec.describe FlagPolicy do
  after { Current.workspace = nil }

  def policy(user, record) = described_class.new(user, record)

  it "lets a member who sees it flag it, in their own name, in this community" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    expect(policy(flagger, Flag.new(flaggable: memory, flagger: flagger, reason: "x")).create?).to be(true)
    expect(policy(flagger, Flag.new(flaggable: memory, flagger: author, reason: "x")).create?).to be(false)
    expect(policy(author, Flag.new(flaggable: memory, flagger: author, reason: "x")).create?).to be(false)
  end

  it "refuses, without raising, something that is neither a memory nor a resource, or doesn't exist" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user

    [ Flag.new(flaggable_type: "User", flaggable_id: author.id, flagger: flagger, reason: "x"),
      Flag.new(flaggable_type: "Memory", flaggable_id: 0, flagger: flagger, reason: "x") ].each do |record|
      expect(policy(flagger, record).create?).to be(false)
    end
  end

  it "refuses an item from another community than the one at hand" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    flagger = create(:membership, workspace: community).user

    elsewhere = create(:workspace)
    create(:membership, workspace: elsewhere, user: flagger)
    theirs = create(:memory, workspace: elsewhere, visibility: "community")

    expect(policy(flagger, Flag.new(flaggable: theirs, flagger: flagger, reason: "x")).create?).to be(false)
  end

  it "lets only a handling admin hide or resolve an open flag" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    record = Flag.create!(flaggable: memory, flagger: flagger, reason: "x")

    expect([ admin, author, flagger ].map { |user| policy(user, record).resolve? }).to eq([ true, false, false ])
    expect(policy(admin, record).hide_now?).to be(true)
    record.resolve!("kept", by: admin)
    expect(policy(admin, record).resolve?).to be(false)
  end

  describe "#hide_directly?" do
    it "lets an admin who sees it hide it in their own name, and nobody else" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      flagger = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      expect(policy(admin, Flag.new(flaggable: memory, flagger: admin, reason: "x")).hide_directly?).to be(true)
      expect(policy(flagger, Flag.new(flaggable: memory, flagger: flagger, reason: "x")).hide_directly?).to be(false)
      expect(policy(admin, Flag.new(flaggable: memory, flagger: flagger, reason: "x")).hide_directly?).to be(false)
    end

    it "refuses an admin hiding their own memory" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user

      theirs = create(:memory, workspace: community, author: admin, visibility: "community")

      expect(policy(admin, Flag.new(flaggable: theirs, flagger: admin, reason: "x")).hide_directly?).to be(false)
    end
  end

  describe "an operator" do
    it "resolves a flag involving the only admin, from outside the community" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      flagger = create(:membership, workspace: community).user
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      theirs = create(:memory, workspace: community, author: admin, visibility: "community")
      record = Flag.create!(flaggable: theirs, flagger: flagger, reason: "x")
      Current.workspace = nil

      expect(policy(operator, record)).to have_attributes(resolve?: true, hide_now?: true)
    end

    it "has nothing to resolve while an admin can" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      flagger = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      admin
      record = Flag.create!(flaggable: memory, flagger: flagger, reason: "x")

      expect(policy(operator, record).resolve?).to be(false)
    end
  end

  it "shows who raised it to the handlers and the flagger, not to an admin it is about" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    admin = create(:membership, :admin, workspace: community).user
    flagger = create(:membership, workspace: community).user

    sage = create(:membership, :admin, workspace: community).user
    community.update!(anonymous_posting: true)
    theirs = create(:memory, workspace: community, author: admin, visibility: "community", anonymous: true)
    record = Flag.create!(flaggable: theirs, flagger: flagger, reason: "x")

    expect([ admin, sage, flagger ].map { |user| policy(user, record).see_who_raised? }).to eq([ false, true, true ])
  end

  describe "someone who hid the memory for themselves" do
    it "can still flag it, or one of its resources or comments" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      flagger = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      comment = Comment.create!(commentable: memory, author: author, body: "x")
      reflection = create(:memory_resource, memory: memory, contributor: admin)
      reply = Comment.create!(commentable: reflection, author: author, body: "x")
      memory.hide_for!(flagger)

      [ memory, memory.resources.first, comment, reply ].each do |item|
        expect(policy(flagger, Flag.new(flaggable: item, flagger: flagger, reason: "x")).create?).to be(true), item.class.name
        expect(Flag.create!(flaggable: item, flagger: flagger, reason: "x")).to be_persisted
      end
    end

    it "as an admin, can still hide it directly, and handle a flag on it" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      flagger = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      memory.hide_for!(admin)
      flag = Flag.create!(flaggable: memory, flagger: flagger, reason: "x")

      expect(policy(admin, Flag.new(flaggable: memory, flagger: admin, reason: "x")).hide_directly?).to be(true)
      expect(policy(admin, flag)).to have_attributes(resolve?: true, hide_now?: true)
    end
  end

  it "refuses someone the author blocked, and someone removed for cause" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    Block.create!(workspace: community, blocker: author, blocked: flagger)
    removed = create(:membership, workspace: community).user
    community.memberships.find_by!(user: removed).remove_for_cause!(by: admin, reason: "Harassment.")

    expect(policy(flagger, Flag.new(flaggable: memory, flagger: flagger)).create?).to be(false)
    expect(policy(removed, Flag.new(flaggable: memory, flagger: removed)).create?).to be(false)
  end
end
