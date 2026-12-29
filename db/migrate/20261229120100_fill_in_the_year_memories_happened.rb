class FillInTheYearMemoriesHappened < ActiveRecord::Migration[8.2]
  # The date is encrypted, so each is read here; it starts with its year, however exact it is.
  class Dated < ActiveRecord::Base
    self.table_name = "memories"
    encrypts :happened
  end

  def up
    dated = Dated.where.not(happened: nil)
    dated.find_each { |memory| memory.update_columns(happened_year: memory.happened[/\A\d{4}/]&.to_i) }

    # Again once the deploy's old container is gone: until then it saves dates without their year. By name, so this
    # still runs after the job is removed.
    job = "Memory::MatchYearsJob".safe_constantize
    job.set(wait: 10.minutes).perform_later if job && dated.exists?
  end

  # The column goes with the migration before this one; the date itself is untouched.
  def down
  end
end
