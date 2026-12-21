require "rails_helper"

RSpec.describe "config/initializers/invitations.rb" do
  def load_with(limit: 3, lifetime: 7.days)
    allow(Rails.configuration.x.invitations).to receive_messages(recipient_daily_limit: limit, lifetime: lifetime)
    load Rails.root.join("config/initializers/invitations.rb")
  end

  [ 0, "3", nil ].each do |value|
    it "refuses a daily limit of #{value.inspect}" do
      expect { load_with(limit: value) }.to raise_error(ArgumentError, /recipient_daily_limit/)
    end
  end

  it "accepts a daily limit of 3" do
    expect { load_with(limit: 3) }.not_to raise_error
  end

  [ 1.day, 84.hours, 31.days, 14, "14 days", nil ].each do |value|
    it "refuses a lifetime of #{value.inspect}" do
      expect { load_with(lifetime: value) }.to raise_error(ArgumentError, /invitations\.lifetime/)
    end
  end

  [ 2.days, 7.days, 14.days, 30.days ].each do |value|
    it "accepts a lifetime of #{value.inspect}" do
      expect { load_with(lifetime: value) }.not_to raise_error
    end
  end

  it "ships a lifetime of 14 days" do
    expect(Rails.configuration.x.invitations.lifetime).to eq(14.days)
  end
end
