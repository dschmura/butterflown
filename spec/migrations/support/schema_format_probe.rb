ActiveRecord::Migration.verbose = false

names = ActiveRecord::Base.configurations.configs_for(env_name: "development").map(&:name) - [ "primary" ]

results = names.to_h do |name|
  file = Rails.root.join("db/#{name}_schema.rb")
  config = ActiveRecord::DatabaseConfigurations::HashConfig.new(Rails.env, name, adapter: "sqlite3", database: ":memory:")
  dumped = ActiveRecord::Tasks::DatabaseTasks.with_temporary_connection(config) do |connection|
    load file
    ActiveRecord::SchemaDumper.dump(connection.pool, StringIO.new).string
  end
  [ name, dumped == file.read ]
end

puts "UNCHANGED_BY_A_DUMP #{results.to_json}"
