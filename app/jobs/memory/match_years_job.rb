class Memory
  # Puts right any year that doesn't go with its memory's date, as the old version leaves them while a deploy
  # switches over. See /docs/developer/memories.
  class MatchYearsJob < ApplicationJob
    queue_as :low

    def perform
      Memory.where.not(happened: nil).or(Memory.where.not(happened_year: nil)).find_each do |memory|
        next if memory.year_matches_date?

        # Read again under the lock: its author may be saving another date.
        memory.with_lock { memory.match_year_to_date }
      end
    end
  end
end
