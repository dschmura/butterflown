class FillInTheYearMemoriesHappened < ActiveRecord::Migration[8.2]
  # The date is encrypted, so each is read here; it starts with its year, however exact it is.
  class Dated < ActiveRecord::Base
    self.table_name = "memories"
    encrypts :happened
  end

  def up
    Dated.where.not(happened: nil).find_each { |memory| memory.update_columns(happened_year: memory.happened[/\A\d{4}/]&.to_i) }
  end

  # The column goes with the migration before this one; the date itself is untouched.
  def down
  end
end
