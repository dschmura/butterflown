# frozen_string_literal: true

module MigrationRunner
  def run_up
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }
  end
end
