# Whether the policy under test lets this user create this record.
module PolicyCreateHelpers
  def allowed?(user, record) = described_class.new(user, record).create?
end

RSpec.configure do |config|
  config.include PolicyCreateHelpers, file_path: %r{spec/policies/}
end
