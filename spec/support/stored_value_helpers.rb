# One value as the database holds it, before any model decrypts or casts it.
module StoredValueHelpers
  def stored_value(sql) = ActiveRecord::Base.connection.select_value(sql)
end

RSpec.configure { |config| config.include StoredValueHelpers }
