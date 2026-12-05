require "rails_helper"

RSpec.describe Mention, type: :model, community_members: true do
  describe ".of" do
    it "finds every mention of them they can still answer, and none in a community they are still joining" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      person = member_in(community)
      mention = resource.mention(person: person, by: author)
      elsewhere = create(:workspace, max_members: 20)
      create(:membership, workspace: elsewhere, user: person, joining_step: "mentions")
      joining = create(:memory, workspace: elsewhere, visibility: "community").resources.first.mention(person: person, by: elsewhere.memberships.where.not(user: person).first.user)

      expect(joining).to be_persisted
      expect(described_class.of(person)).to eq([ mention ])
      expect(described_class.awaiting_answer_from(person)).to eq([ mention ])
    end

    context "with a block between them and whoever mentioned them" do
      it "leaves out a mention by someone they blocked after it was made" do
        community = create(:workspace, max_members: 20, anonymous_posting: true)
        author = create(:membership, workspace: community).user
        memory = create(:memory, workspace: community, author: author, visibility: "community")
        resource = memory.resources.first
        person = member_in(community)
        adder = member_in(community)
        mention = resource.mention(person: person, by: adder)

        expect(described_class.of(person)).to eq([ mention ])

        Block.create!(workspace: community, blocker: person, blocked: adder)

        expect(described_class.of(person)).to be_empty
        expect(described_class.awaiting_answer_from(person)).to be_empty
      end

      it "leaves out a mention by someone who blocked them, as every read leaves out a blocked person" do
        community = create(:workspace, max_members: 20, anonymous_posting: true)
        author = create(:membership, workspace: community).user
        memory = create(:memory, workspace: community, author: author, visibility: "community")
        resource = memory.resources.first
        person = member_in(community)
        adder = member_in(community)
        resource.mention(person: person, by: adder)

        Block.create!(workspace: community, blocker: adder, blocked: person)

        expect(described_class.of(person)).to be_empty
      end

      it "keeps one under a block made only in another community, and leaves it out once that block is everywhere" do
        community = create(:workspace, max_members: 20, anonymous_posting: true)
        author = create(:membership, workspace: community).user
        memory = create(:memory, workspace: community, author: author, visibility: "community")
        resource = memory.resources.first
        person = member_in(community)
        adder = member_in(community)
        mention = resource.mention(person: person, by: adder)

        other = create(:workspace, max_members: 20)
        [ person, adder ].each { |user| create(:membership, workspace: other, user: user) }
        block = Block.create!(workspace: other, blocker: person, blocked: adder)
        expect(described_class.of(person)).to eq([ mention ])

        block.update!(everywhere: true)

        expect(described_class.of(person)).to be_empty
      end

      it "keeps their mentions by anyone else" do
        community = create(:workspace, max_members: 20, anonymous_posting: true)
        author = create(:membership, workspace: community).user
        memory = create(:memory, workspace: community, author: author, visibility: "community")
        resource = memory.resources.first
        person = member_in(community)
        adder = member_in(community)
        resource.mention(person: person, by: adder)

        Block.create!(workspace: community, blocker: person, blocked: adder)
        by_the_author = create(:memory, workspace: community, author: author, visibility: "community").resources.first.mention(person: person, by: author)

        expect(described_class.of(person)).to eq([ by_the_author ])
      end
    end
  end

  it "keeps a typed name to a hundred characters" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    resource = memory.resources.first

    expect(resource.mention(by: author, name: "x" * 101).errors.of_kind?(:typed_name, :too_long)).to be(true)
    expect(resource.mention(by: author, name: "x" * 100)).to be_persisted
  end

  describe "a new mention's state" do
    it "waits for someone who approves their mentions, for 14 days" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      person = member_in(community)
      freeze_time do
        mention = resource.mention(person: person, by: author)

        expect(mention).to have_attributes(state: "pending", persisted?: true, expires_at: 14.days.from_now)
      end
    end

    it "shows at once for someone okay appearing" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      expect(resource.mention(person: member_in(community, mention_setting: "okay"), by: author).state).to eq("approved")
    end

    it "shows at once when you mention yourself" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      mentioned_by = member_in(community)

      expect(resource.mention(person: mentioned_by, by: mentioned_by).state).to eq("approved")
    end

    it "shows a typed name at once, granting nothing" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      mention = resource.mention(name: "Coach Ellery", by: author)

      expect(mention).to have_attributes(state: "approved", mentioned_user: nil, typed_name: "Coach Ellery")
    end

    it "starts no clock while the memory is private to its author" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      memory.update_columns(visibility: "only_me")

      expect(resource.mention(person: member_in(community), by: author).expires_at).to be_nil
    end
  end

  describe "refusals" do
    it "refuses a mention on an anonymous memory" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      memory.resources.first

      anonymous = create(:memory, workspace: community, author: author, anonymous: true)

      mention = anonymous.resources.first.mention(person: member_in(community), by: author)

      expect(mention.errors).to be_added(:base, :anonymous_memory)
    end

    it "refuses mentioning someone who isn't a community_member, or has left, by account" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      leaver = create(:membership, :deactivated, workspace: community).user

      [ create(:user), leaver ].each do |person|
        expect(resource.mention(person: person, by: author).errors).to be_added(:mentioned_user, :not_mentionable)
      end
    end

    it "refuses both a person and a typed name, or neither" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      expect(resource.mention(person: member_in(community), name: "Someone", by: author).errors).to be_added(:base, :person_or_name)
      expect(resource.mention(by: author).errors).to be_added(:base, :person_or_name)
    end

    it "refuses mentioning someone they blocked, with the same answer as for a non-member" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      blocker = member_in(community)
      blocked = member_in(community)
      Block.create!(workspace: community, blocker: blocker, blocked: blocked)

      expect(resource.mention(person: blocked, by: blocker).errors).to be_added(:mentioned_user, :not_mentionable)
    end

    # Q102 and 9b: refusing would tell the mentioner they were blocked. It saves, off, and waits for no one.
    it "saves a mention of someone who blocked them, unnamed, so nothing tells them about the block" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      blocker = member_in(community)
      blocked = member_in(community)
      Block.create!(workspace: community, blocker: blocker, blocked: blocked)

      mention = resource.mention(person: blocker, by: blocked)

      expect(mention).to have_attributes(persisted?: true, state: "unnamed", expires_at: nil)
      expect(mention.name_shown?).to be(false)
      expect(described_class.awaiting_answer_from(blocker)).to be_empty
    end

    it "saves one unnamed under an everywhere block from another community, and not under a local one there" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      blocker = member_in(community)
      blocked = member_in(community)
      other = create(:workspace, max_members: 20)
      [ blocker, blocked ].each { |user| create(:membership, workspace: other, user: user) }
      Block.create!(workspace: other, blocker: blocker, blocked: blocked)
      expect(resource.mention(person: blocker, by: blocked).state).to eq("pending")

      Block.find_by!(workspace: other).update!(everywhere: true)
      another = create(:memory, workspace: community, author: author, visibility: "community").resources.first
      expect(another.mention(person: blocker, by: blocked).state).to eq("unnamed")
    end

    it "mentions a person once per resource, in the database too" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      person = member_in(community)
      resource.mention(person: person, by: author)

      expect(resource.mention(person: person, by: author).errors.of_kind?(:mentioned_user_id, :taken)).to be true
      expect { Mention.new(memory_resource: resource, mentioned_user: person, mentioned_by: author, state: "approved", state_changed_at: Time.current).save!(validate: false) }
        .to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "the mentioned person's choices" do
    it "approves, removes and restores, with no say from the author" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)
      mention = resource.mention(person: person, by: author)

      mention.approve!
      expect(mention.reload.state).to eq("approved")

      mention.unname!
      expect(mention.reload.state).to eq("unnamed")

      mention.restore!
      expect(mention.reload.state).to eq("approved")
    end

    it "shows the name only once approved, and not once they take it off" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)
      mention = resource.mention(person: person, by: author)

      expect(mention.name_shown?).to be false

      mention.approve!
      expect(mention.name_shown?).to be true

      mention.unname!
      expect(mention.name_shown?).to be false
    end

    it "reads as unnamed once the person who mentioned them and they have a block between them" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)
      mention = resource.mention(person: person, by: author)

      mention.approve!
      expect(mention.name_shown?).to be true

      Block.create!(workspace: community, blocker: person, blocked: author)

      expect(mention.reload.name_shown?).to be false
    end

    it "reads as unnamed under an everywhere block made in another community, and not under a local one there" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)
      mention = resource.mention(person: person, by: author)

      mention.approve!
      other = create(:workspace, max_members: 20)
      [ person, author ].each { |user| create(:membership, workspace: other, user: user) }

      Block.create!(workspace: other, blocker: person, blocked: author)
      expect(mention.reload.name_shown?).to be true

      Block.find_by!(workspace: other).update!(everywhere: true)
      expect(mention.reload.name_shown?).to be false
    end

    it "reads as unnamed when they have a block with the memory's author, whoever mentioned them" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)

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
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)

      third = create(:membership, workspace: community).user
      by_someone_else = resource.mention(person: person, by: third).tap(&:approve!)

      Block.create!(workspace: community, blocker: person, blocked: third)

      expect(by_someone_else.reload.name_shown?).to be false
    end

    it "is still named when the block with the author is in another community only" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first
      person = member_in(community)

      third = create(:membership, workspace: community).user
      by_someone_else = resource.mention(person: person, by: third).tap(&:approve!)
      other = create(:workspace, max_members: 20)
      [ person, author ].each { |user| create(:membership, workspace: other, user: user) }

      Block.create!(workspace: other, blocker: person, blocked: author)

      expect(by_someone_else.reload.name_shown?).to be true
    end

    it "always shows a typed name" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      expect(resource.mention(name: "Coach Ellery", by: author).name_shown?).to be true
    end
  end

  describe ".lapse_overdue" do
    it "turns pending mentions past their 14 days unnamed, and leaves the rest" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      overdue = resource.mention(person: member_in(community), by: author).tap { |t| t.update_columns(expires_at: 1.hour.ago) }
      waiting = resource.mention(person: member_in(community), by: author)
      approved = resource.mention(person: member_in(community, mention_setting: "okay"), by: author)
      memory.update_columns(visibility: "only_me")
      draft = resource.mention(person: member_in(community), by: author)

      Mention.lapse_overdue(now: Time.current)

      expect([ overdue, waiting, approved, draft ].map { |t| t.reload.state }).to eq(%w[unnamed pending approved pending])
    end

    it "lapses one kept off their mentions page by a block into unnamed, naming and telling nobody" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      person = member_in(community)
      adder = member_in(community)
      hidden = resource.mention(person: person, by: adder).tap { |mention| mention.update_columns(expires_at: 1.hour.ago) }
      Block.create!(workspace: community, blocker: person, blocked: adder)

      expect { Mention.lapse_overdue(now: Time.current) }.not_to change(Noticed::Event, :count)

      expect(hidden.reload).to have_attributes(state: "unnamed", name_shown?: false)
      expect(described_class.of(person)).to be_empty
    end
  end

  describe "sight" do
    it "lets a mention from the author keep someone in the audience, and a mention from anyone else not" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      viewer = member_in(community)
      by_author = member_in(community)
      by_viewer = member_in(community)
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
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      waiting = member_in(community)
      taken_off = member_in(community)
      resource.mention(person: waiting, by: author)
      resource.mention(person: taken_off, by: author).unname!

      memory.update!(visibility: "specific_people", person_ids: [ member_in(community).id ])

      expect(Memory.visible_to(waiting)).to include(memory)
      expect(Memory.visible_to(taken_off)).to include(memory)
    end

    it "keeps a memory with mentions from becoming anonymous" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      resource.mention(person: member_in(community), by: author)

      expect(memory.update(anonymous: true)).to be false
      expect(memory.errors).to be_added(:anonymous, :has_mentions)
    end
  end

  describe ".visible_to" do
    it "lists only mentions on memories the viewer can see" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      person = member_in(community)
      onlooker = member_in(community)
      seen = resource.mention(person: person, by: author)
      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")
      hidden = private_memory.resources.first.mention(person: person, by: author)

      expect(Mention.visible_to(onlooker)).to contain_exactly(seen)
      expect(Mention.visible_to(author)).to contain_exactly(seen, hidden)
      expect(Mention.visible_to(nil)).to be_empty
    end

    it "leaves out mentions on a resource the viewer asked to have removed, or that an admin hid" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      resource = memory.resources.first

      viewer = member_in(community)
      mention = resource.mention(person: member_in(community), by: author)
      RemovalRequest.create!(memory_resource: resource, requester: viewer, recipients: "admins", reason: "x")

      expect(Mention.visible_to(viewer)).not_to include(mention)

      onlooker = member_in(community)
      resource.hide!
      expect(Mention.visible_to(onlooker)).not_to include(mention)
    end
  end

  it "stores a typed name encrypted" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    resource = memory.resources.first

    mention = resource.mention(name: "Coach Ellery", by: author)

    stored = Mention.connection.select_value("SELECT typed_name FROM mentions WHERE id = #{mention.id}")

    expect(stored).to be_present
    expect(stored).not_to include("Ellery")
  end

  it "leaves no trace in the community's activity feed" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    resource = memory.resources.first

    person = member_in(community)

    expect { resource.mention(person: person, by: author) }.not_to change(ActivityLog, :count)
  end
end
