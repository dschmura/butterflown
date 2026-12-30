require "rails_helper"

RSpec.describe DeletedRetention do
  def days_for(value) = described_class.days({ "DELETED_RETENTION_DAYS" => value }.compact)

  def problem_with(value) = described_class.problem({ "DELETED_RETENTION_DAYS" => value }.compact)

  it "keeps deleted things 30 days unless an app says otherwise" do
    expect([ nil, "", " " ].map { days_for(it) }).to eq([ 30, 30, 30 ])
  end

  it "takes a whole number of days" do
    expect([ "90", " 14 ", "1" ].map { days_for(it) }).to eq([ 90, 14, 1 ])
  end

  it "keeps them forever when told never, which is no problem" do
    expect(days_for("never")).to be_nil
    expect(problem_with("never")).to be_nil
  end

  it "keeps them forever when the setting can't be read, and says so" do
    [ "30d", "0", "-5", "1.5", "0x10", "30\n7", "9" * 20 ].each do |value|
      expect(days_for(value)).to be_nil, value.inspect
      expect(problem_with(value)).to include("DELETED_RETENTION_DAYS", value.inspect)
    end
  end

  it "answers the moment before which a deleted thing goes, or none" do
    freeze_time do
      expect(described_class.cutoff({ "DELETED_RETENTION_DAYS" => "7" })).to eq(7.days.ago)
      expect(described_class.cutoff({ "DELETED_RETENTION_DAYS" => "never" })).to be_nil
    end
  end
end
