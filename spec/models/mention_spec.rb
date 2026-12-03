require "rails_helper"

RSpec.describe Mention, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20, anonymous_posting: true) }
  let(:author) { create(:membership, workspace: community).user }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let!(:resource) { memory.resources.first }

  describe ".of" do
    it "finds every mention of them they can still answer, and none in a community they are still joining" do
      person = community_member
      mention = resource.mention(person: person, by: author)
      elsewhere = create(:workspace, max_members: 20)
      create(:membership, workspace: elsewhere, user: person, joining_step: "mentions")
      joining = create(:memory, workspace: elsewhere, visibility: "community").resources.first.mention(person: person, by: elsewhere.memberships.where.not(user: person).first.user)

      expect(joining).to be_persisted
      expect(described_class.of(person)).to eq([ mention ])
      expect(described_class.awaiting_answer_from(person)).to eq([ mention ])
    end

    context "with a block between them and whoever mentioned them" do
      let(:person) { community_member }
      let(:adder) { community_member }
      let!(:mention) { resource.mention(person: person, by: adder) }

      it "leaves out a mention by someone they blocked after it was made" do
        expect(described_class.of(person)).to eq([ mention ])

        Block.create!(workspace: community, blocker: person, blocked: adder)

        expect(described_class.of(person)).to be_empty
        expect(described_class.awaiting_answer_from(person)).to be_empty
      end

      it "leaves out a mention by someone who blocked them, as every read leaves out a blocked person" do
        Block.create!(workspace: community, blocker: adder, blocked: person)

        expect(described_class.of(person)).to be_empty
      end

      it "keeps one under a block made only in another community, and leaves it out once that block is everywhere" do
        other = create(:workspace, max_members: 20)
        [ person, adder ].each { |user| create(:membership, workspace: other, user: user) }
        block = Block.create!(workspace: other, blocker: person, blocked: adder)
        expect(described_class.of(person)).to eq([ mention ])

        block.update!(everywhere: true)

        expect(described_class.of(person)).to be_empty
      end

      it "keeps their mentions by anyone else" do
        Block.create!(workspace: community, blocker: person, blocked: adder)
        by_the_author = create(:memory, workspace: community, author: author, visibility: "community").resources.first.mention(person: person, by: author)

        expect(described_class.of(person)).to eq([ by_the_author ])
      end
    end
  end

  it "keeps a typed name to a hundred characters" do
    expect(resource.mention(by: author, name: "x" * 101).errors.of_kind?(:typed_name, :too_long)).to be(true)
    expect(resource.mention(by: author, name: "x" * 100)).to be_persisted
  end

  describe "a new mention's state" do
    it "waits for someone who approves their mentions, for 14 days" do
      person = community_member
      freeze_time do
        mention = resource.mention(person: person, by: author)

        expect(mention).to have_attributes(state: "pending", persisted?: true, expires_at: 14.days.from_now)
      end
    end

    it "shows at once for someone okay appearing" do
      expect(resource.mention(person: community_member(mention_setting: "okay"), by: author).state).to eq("approved")
    end

    it "shows at once when you mention yourself" do
      mentioned_by = community_member

      expect(resource.mention(person: mentioned_by, by: mentioned_by).state).to eq("approved")
    end

    it "shows a typed name at once, granting nothing" do
      mention = resource.mention(name: "Coach Ellery", by: author)

      expect(mention).to have_attributes(state: "approved", mentioned_user: nil, typed_name: "Coach Ellery")
    end

    it "starts no clock while the memory is private to its author" do
      memory.update_columns(visibility: "only_me")

      expect(resource.mention(person: community_member, by: author).expires_at).to be_nil
    end
  end

  describe "refusals" do
    it "refuses a mention on an anonymous memory" do
      anonymous = create(:memory, workspace: community, author: author, anonymous: true)

      mention = anonymous.resources.first.mention(person: community_member, by: author)

      expect(mention.errors).to be_added(:base, :anonymous_memory)
    end

    it "refuses mentioning someone who isn't a community_member, or has left, by account" do
      leaver = create(:membership, :deactivated, workspace: community).user

      [ create(:user), leaver ].each do |person|
        expect(resource.mention(person: person, by: author).errors).to be_added(:mentioned_user, :not_mentionable)
      end
    end

    it "refuses both a person and a typed name, or neither" do
      expect(resource.mention(person: community_member, name: "Someone", by: author).errors).to be_added(:base, :person_or_name)
      expect(resource.mention(by: author).errors).to be_added(:base, :person_or_name)
    end

    it "refuses mentioning someone they blocked, with the same answer as for a non-member" do
      blocker = community_member
      blocked = community_member
      Block.create!(workspace: community, blocker: blocker, blocked: blocked)

      expect(resource.mention(person: blocked, by: blocker).errors).to be_added(:mentioned_user, :not_mentionable)
    end

    # Q102 and 9b: refusing would tell the mentioner they were blocked. It saves, off, and waits for no one.
    it "saves a mention of someone who blocked them, unnamed, so nothing tells them about the block" do
      blocker = community_member
      blocked = community_member
      Block.create!(workspace: community, blocker: blocker, blocked: blocked)

      mention = resource.mention(person: blocker, by: blocked)

      expect(mention).to have_attributes(persisted?: true, state: "unnamed", expires_at: nil)
      expect(mention.name_shown?).to be(false)
      expect(described_class.awaiting_answer_from(blocker)).to be_empty
    end

    it "saves one unnamed under an everywhere block from another community, and not under a local one there" do
      blocker = community_member
      blocked = community_member
      other = create(:workspace, max_members: 20)
      [ blocker, blocked ].each { |user| create(:membership, workspace: other, user: user) }
      Block.create!(workspace: other, blocker: blocker, blocked: blocked)
      expect(resource.mention(person: blocker, by: blocked).state).to eq("pending")

      Block.find_by!(workspace: other).update!(everywhere: true)
      another = create(:memory, workspace: community, author: author, visibility: "community").resources.first
      expect(another.mention(person: blocker, by: blocked).state).to eq("unnamed")
    end

    it "mentions a person once per resource, in the database too" do
      person = community_member
      resource.mention(person: person, by: author)

      expect(resource.mention(person: person, by: author).errors.of_kind?(:mentioned_user_id, :taken)).to be true
      expect { Mention.new(memory_resource: resource, mentioned_user: person, mentioned_by: author, state: "approved", state_changed_at: Time.current).save!(validate: false) }
        .to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "the mentioned person's choices" do
    let(:person) { community_member }
    let(:mention) { resource.mention(person: person, by: author) }

    it "approves, removes and restores, with no say from the author" do
      mention.approve!
      expect(mention.reload.state).to eq("approved")

      mention.unname!
      expect(mention.reload.state).to eq("unnamed")

      mention.restore!
      expect(mention.reload.state).to eq("approved")
    end

    it "shows the name only once approved, and not once they take it off" do
      expect(mention.name_shown?).to be false

      mention.approve!
      expect(mention.name_shown?).to be true

      mention.unname!
      expect(mention.name_shown?).to be false
    end

    it "reads as unnamed once the person who mentioned them and they have a block between them" do
      mention.approve!
      expect(mention.name_shown?).to be true

      Block.create!(workspace: community, blocker: person, blocked: author)

      expect(mention.reload.name_shown?).to be false
    end

    it "reads as unnamed under an everywhere block made in another community, and not under a local one there" do
      mention.approve!
      other = create(:workspace, max_members: 20)
      [ person, author ].each { |user| create(:membership, workspace: other, user: user) }

      Block.create!(workspace: other, blocker: person, blocked: author)
      expect(mention.reload.name_shown?).to be true

      Block.find_by!(workspace: other).update!(everywhere: true)
      expect(mention.reload.name_shown?).to be false
    end

    it "reads as unnamed when they have a block with the memory's author, whoever mentioned them" do
      third = create(:membership, workspace: community).user
      by_someone_else = resource.mention(person: person, by: third).tap(&:approve!)
      expect(by_someone_else.name_shown?).to be true

      Block.create!(workspace: community, blocker: author, blocked: person)
      expect(by_someone_else.reload.name_shown?).to be false

      Block.delete_all
      Block.create!(workspace: community, blocker: person, blocked: author)
      expect(by_someone_else.reload.name_shown?).to be false
    end

    it "reads as unnamed under a block with whoever mentioned them, even with none with the author" do
      third = create(:membership, workspace: community).user
      by_someone_else = resource.mention(person: person, by: third).tap(&:approve!)

      Block.create!(workspace: community, blocker: person, blocked: third)

      expect(by_someone_else.reload.name_shown?).to be false
    end

    it "is still named when the block with the author is in another community only" do
      third = create(:membership, workspace: community).user
      by_someone_else = resource.mention(person: person, by: third).tap(&:approve!)
      other = create(:workspace, max_members: 20)
      [ person, author ].each { |user| create(:membership, workspace: other, user: user) }

      Block.create!(workspace: other, blocker: person, blocked: author)

      expect(by_someone_else.reload.name_shown?).to be true
    end

    it "always shows a typed name" do
      expect(resource.mention(name: "Coach Ellery", by: author).name_shown?).to be true
    end
  end

  describe ".lapse_overdue" do
    it "turns pending mentions past their 14 days unnamed, and leaves the rest" do
      overdue = resource.mention(person: community_member, by: author).tap { |t| t.update_columns(expires_at: 1.hour.ago) }
      waiting = resource.mention(person: community_member, by: author)
      approved = resource.mention(person: community_member(mention_setting: "okay"), by: author)
      memory.update_columns(visibility: "only_me")
      draft = resource.mention(person: community_member, by: author)

      Mention.lapse_overdue(now: Time.current)

      expect([ overdue, waiting, approved, draft ].map { |t| t.reload.state }).to eq(%w[unnamed pending approved pending])
    end

    it "lapses one kept off their mentions page by a block into unnamed, naming and telling nobody" do
      person = community_member
      adder = community_member
      hidden = resource.mention(person: person, by: adder).tap { |mention| mention.update_columns(expires_at: 1.hour.ago) }
      Block.create!(workspace: community, blocker: person, blocked: adder)

      expect { Mention.lapse_overdue(now: Time.current) }.not_to change(Noticed::Event, :count)

      expect(hidden.reload).to have_attributes(state: "unnamed", name_shown?: false)
      expect(described_class.of(person)).to be_empty
    end
  end

  describe "sight" do
    it "lets a mention from the author keep someone in the audience, and a mention from anyone else not" do
      viewer = community_member
      by_author = community_member
      by_viewer = community_member
      resource.mention(person: by_author, by: author)
      resource.mention(person: by_viewer, by: viewer)

      memory.update!(visibility: "specific_people")

      expect(Memory.visible_to(by_author)).to include(memory)
      expect(Memory.visible_to(by_viewer)).not_to include(memory)
      expect(Memory.visible_to(viewer)).not_to include(memory)
    end

    # The spec: "A tagged member can always see what they're tagged in", and access and tag go together. A pending
    # person must read the memory to answer, and unnamed is a state of the tag, not its removal.
    it "lets the author's mention grant sight while it waits for an answer and after the name is taken off" do
      waiting = community_member
      taken_off = community_member
      resource.mention(person: waiting, by: author)
      resource.mention(person: taken_off, by: author).unname!

      memory.update!(visibility: "specific_people", person_ids: [ community_member.id ])

      expect(Memory.visible_to(waiting)).to include(memory)
      expect(Memory.visible_to(taken_off)).to include(memory)
    end

    it "keeps a memory with mentions from becoming anonymous" do
      resource.mention(person: community_member, by: author)

      expect(memory.update(anonymous: true)).to be false
      expect(memory.errors).to be_added(:anonymous, :has_mentions)
    end
  end

  describe ".visible_to" do
    it "lists only mentions on memories the viewer can see" do
      person = community_member
      onlooker = community_member
      seen = resource.mention(person: person, by: author)
      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")
      hidden = private_memory.resources.first.mention(person: person, by: author)

      expect(Mention.visible_to(onlooker)).to contain_exactly(seen)
      expect(Mention.visible_to(author)).to contain_exactly(seen, hidden)
      expect(Mention.visible_to(nil)).to be_empty
    end

    it "leaves out mentions on a resource the viewer asked to have removed, or that an admin hid" do
      viewer = community_member
      mention = resource.mention(person: community_member, by: author)
      RemovalRequest.create!(memory_resource: resource, requester: viewer, recipients: "admins", reason: "x")

      expect(Mention.visible_to(viewer)).not_to include(mention)

      onlooker = community_member
      resource.hide!
      expect(Mention.visible_to(onlooker)).not_to include(mention)
    end
  end

  it "stores a typed name encrypted" do
    mention = resource.mention(name: "Coach Ellery", by: author)

    stored = Mention.connection.select_value("SELECT typed_name FROM mentions WHERE id = #{mention.id}")

    expect(stored).to be_present
    expect(stored).not_to include("Ellery")
  end

  it "leaves no trace in the community's activity feed" do
    person = community_member

    expect { resource.mention(person: person, by: author) }.not_to change(ActivityLog, :count)
  end
end
