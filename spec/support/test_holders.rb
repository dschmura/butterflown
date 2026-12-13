# frozen_string_literal: true

# A holder that exists only in the test database, standing in for a fork's own model. See /docs/developer/stored-files.
class TestHolder < ApplicationRecord
  include HoldsFiles

  belongs_to :workspace, optional: true

  holds_file :recording, kinds: %i[audio video]
  holds_file :picture, kinds: %i[image]
end

# After the schema load, which would drop it; db/schema.rb never sees it.
RSpec.configure do |config|
  config.before(:suite) do
    ActiveRecord::Base.connection.create_table(:test_holders, if_not_exists: true) do |t|
      t.integer :workspace_id
      t.timestamps
    end
  end
end
