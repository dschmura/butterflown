require "rails_helper"

RSpec.describe StoredFile::NewFileBudget do
  it "lets a spend over the limit through when the store answers nil, as Rails' rate_limit does" do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::NullStore.new)

    expect(described_class.spend(build_stubbed(:user), described_class::LIMIT + 1)).to be(true)
  end
end
