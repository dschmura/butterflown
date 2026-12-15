require "rails_helper"

RSpec.describe StoredFilePolicy do
  it "shows a file to whoever the file says may see it" do
    stored_file = build_stubbed(:stored_file)
    viewer = create(:user)
    allow(stored_file).to receive(:visible_to?).with(viewer).and_return(true)

    expect(described_class.new(viewer, stored_file).show?).to be(true)
  end

  it "refuses a file to whoever the file says may not see it" do
    stored_file = build_stubbed(:stored_file)
    viewer = create(:user)
    allow(stored_file).to receive(:visible_to?).with(viewer).and_return(false)

    expect(described_class.new(viewer, stored_file).show?).to be(false)
  end

  it "gives the original to whoever the file says it is for, and to no one else" do
    stored_file = build_stubbed(:stored_file)
    owner = create(:user)
    other = create(:user)
    allow(stored_file).to receive(:original_for?) { |user| user == owner }

    expect(described_class.new(owner, stored_file).original?).to be(true)
    expect(described_class.new(other, stored_file).original?).to be(false)
  end
end
