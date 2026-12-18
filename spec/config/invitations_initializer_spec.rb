require "rails_helper"

RSpec.describe "config/initializers/invitations.rb" do
  def load_with_limit(value)
    allow(Rails.configuration.x.invitations).to receive(:recipient_daily_limit).and_return(value)
    load Rails.root.join("config/initializers/invitations.rb")
  end

  [ 0, "3", nil ].each do |value|
    it "refuses a daily limit of #{value.inspect}" do
      expect { load_with_limit(value) }.to raise_error(ArgumentError, /recipient_daily_limit/)
    end
  end

  it "accepts a daily limit of 3" do
    expect { load_with_limit(3) }.not_to raise_error
  end
end
