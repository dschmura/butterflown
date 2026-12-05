require "rails_helper"

RSpec.describe Memory::People, type: :model, community_members: true, taking_part: true do
  def people(viewer, memory:, **options) = described_class.new(memory, viewer: viewer, **options)

  describe "#seen_as" do
    it "names a mention whose name shows, for everyone" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      mention = words.mention(by: author, person: cleo).tap(&:approve!)

      expect(people(member_in(community), memory:).seen_as(mention)).to eq(:named)
    end

    it "shows a mention whose name doesn't show only to the person, whoever added it, and the author" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      adder = member_in(community)
      mention = words.mention(by: adder, person: cleo)

      expect(people(cleo, memory:).seen_as(mention)).to eq(:you)
      expect(people(adder, memory:).seen_as(mention)).to eq(:added_by_you)
      expect(people(author, memory:).seen_as(mention)).to eq(:not_shown)
      expect(people(member_in(community), memory:).seen_as(mention)).to be_nil
    end
  end

  describe "#parts" do
    it "is the author's own parts, and a reflection only when the page was opened from it" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      words = memory.resources.first
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      reflection = memory.add_reflection(by: cleo, body: "I was there.")

      expect(people(cleo, memory:).parts).to eq([ words ])
      expect(people(cleo, part_id: reflection.id, memory:).parts).to eq([ words, reflection ])
      expect(people(cleo, part_id: create(:memory, workspace: community).resources.first.id, memory:).parts).to eq([ words ])
    end
  end

  describe "#widens_audience?" do
    it "asks only the author, only for a person who can't see the memory yet, and never on a private one" do
      community = lakeside
      author = member_in(community)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      named = community_memory(community, author, visibility: "specific_people", person_ids: [ cleo.id ])
      outside = member_in(community)
      ask = ->(on, by, person) { described_class.new(on, viewer: by).widens_audience?(Mention.new(memory_resource: on.resources.first, mentioned_by: by, mentioned_user: person)) }

      expect(ask.(named, author, outside)).to be(true)
      expect(ask.(named, author, cleo)).to be(false)
      expect(ask.(named, cleo, outside)).to be(false)
      expect(ask.(community_memory(community, author, visibility: "only_me"), author, outside)).to be(false)
      expect(described_class.new(named, viewer: author).widens_audience?(Mention.new(memory_resource: named.resources.first, typed_name: "Coach Dev"))).to be(false)
    end
  end

  describe "#asks_first?" do
    it "waits for anyone who approves their mentions, never for the viewer, a typed name or someone okay appearing" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      okay = member_in(community)
      community.memberships.find_by(user: okay).update!(mention_setting: "okay")

      expect([ cleo, okay, author, nil ].map { |person| people(author, memory:).asks_first?(person) }).to eq([ true, false, false, false ])
    end
  end

  describe "#member_named" do
    it "finds the member a typed name belongs to, whatever its case and spacing, and only a current member" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      cleo
      left = member_in(community, user: create(:user, first_name: "Rosa", last_name: "Vale"))
      community.memberships.find_by(user: left).update!(discarded_at: Time.current)

      expect(people(author, memory:).member_named("  cleo   PARK ")).to eq(cleo)
      expect(people(author, memory:).member_named("Rosa Vale")).to be_nil
      expect(people(author, memory:).member_named("Coach Dev")).to be_nil
    end
  end
end
