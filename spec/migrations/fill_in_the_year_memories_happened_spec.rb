require "rails_helper"
require_relative "../../db/migrate/20261229120100_fill_in_the_year_memories_happened"

RSpec.describe FillInTheYearMemoriesHappened, community_members: true, taking_part: true do
  include ActiveJob::TestHelper

  def fill_in = ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }

  it "gives each memory the year its date starts with, and nothing else, however often it runs" do
    community = lakeside
    author = member_in(community)
    kept_as = { "1987-02-14" => 1987, "1987-24" => 1987, "1995~" => 1995, nil => nil }
    memories = kept_as.keys.map { |happened| community_memory(community, author).tap { |memory| memory.update!(happened: happened) } }
    Memory.update_all(happened_year: nil)
    before = memories.map { |memory| memory.reload.updated_at }

    2.times { fill_in }

    expect(memories.map { |memory| memory.reload.happened_year }).to eq(kept_as.values)
    expect(memories.map(&:happened)).to eq(kept_as.keys)
    expect(memories.map(&:updated_at)).to eq(before)
  end

  it "checks the years again ten minutes later, once the old version has stopped saving dates without them" do
    community = lakeside
    carnival(community, member_in(community))

    freeze_time do
      fill_in

      expect(Memory::MatchYearsJob).to have_been_enqueued.at(10.minutes.from_now).once
    end
  end

  it "leaves nothing to do later where no memory has a date, or the job is gone" do
    fill_in
    community = lakeside
    carnival(community, member_in(community))
    hide_const("Memory::MatchYearsJob")
    fill_in

    expect(enqueued_jobs.map { it["job_class"] }).not_to include("Memory::MatchYearsJob")
  end
end
