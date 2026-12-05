require "rails_helper"

# A former member's own page, one per community they left or were removed from, for 90 days. /docs/developer/leaving
RSpec.describe ExitPage, community_members: true, taking_part: true do
  it "is one page per community they left, newest first, until 90 days have passed" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    choir = community_with(ana)
    travel_to(Time.zone.local(2026, 12, 1, 9)) { membership_of(ana, community).leave! }
    travel_to(Time.zone.local(2026, 12, 2, 9)) { membership_of(ana, choir).leave! }

    now = Time.zone.local(2026, 12, 4, 9)
    expect(described_class.all_for(ana, now: now).map(&:workspace)).to eq([ choir, community ])
    expect(described_class.all_for(ana, now: Time.zone.local(2026, 12, 1, 9) + 90.days).map(&:workspace)).to eq([ choir ])
  end

  it "has none for a community they're still in, only for the person who left it" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    membership_of(ben, community).leave!

    expect(described_class.all_for(ana)).to be_empty
    expect { described_class.find(ana, community.slug) }.to raise_error(ActiveRecord::RecordNotFound)
    expect(described_class.find(ben, community.slug).workspace).to eq(community)
  end

  it "has none for a suspended community" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    membership_of(ana, community).leave!
    community.update!(suspended_at: Time.current)

    expect(described_class.all_for(ana)).to be_empty
  end

  it "has none for a deleted community" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    membership_of(ana, community).leave!
    community.discard!

    expect(described_class.all_for(ana)).to be_empty
  end

  it "keeps an archived community's page, for downloading only" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    membership_of(ana, community).leave!
    community.archive!

    expect(described_class.find(ana, community.slug).deleting_allowed?).to be(false)
  end

  it "has none for a place that ended before departures were recorded" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    membership_of(ana, community).update_columns(discarded_at: 1.day.ago, departure: nil)

    expect(described_class.all_for(ana)).to be_empty
  end

  it "counts the days left down to the last one" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")

    travel_to(Time.zone.local(2026, 12, 1, 9)) { membership_of(ana, community).leave! }

    page = described_class.find(ana, community.slug, now: Time.zone.local(2026, 12, 4, 9))

    expect(page.ends_on).to eq(Date.new(2027, 3, 1))
    expect(page.days_left).to eq(87)
  end

  it "holds their own memories and their reflections, and only their own parts of each" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    shared = community_memory(community, ana, body: "The boathouse at dawn.")
    private_one = private_memory(community, ana)
    theirs = community_memory(community, ben, body: "The regatta.")
    create(:memory_resource, memory: theirs, contributor: ana, body: "I rowed that day.")
    create(:memory_resource, memory: shared, contributor: ben, body: "So did I.")
    membership_of(ana, community).leave!

    page = described_class.find(ana, community.slug)

    expect(page.memories).to contain_exactly(shared, private_one)
    expect(page.reflections.map(&:contributor)).to eq([ ana ])
    expect(page.parts_on(shared.id).map(&:body)).to eq([ "The boathouse at dawn." ])
  end

  it "lets them delete unless they were removed for cause" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    membership_of(ana, community).leave!
    expect(described_class.find(ana, community.slug).deleting_allowed?).to be(true)

    membership_of(ben, community).remove_for_cause!(by: person_in(community, "Pat", "Lee", :admin), reason: "Harassment.")
    expect(described_class.find(ben, community.slug).deleting_allowed?).to be(false)
  end
end
