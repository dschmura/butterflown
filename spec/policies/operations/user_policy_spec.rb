require "rails_helper"

RSpec.describe Operations::UserPolicy do
  let(:operator) { create(:user, :operator) }

  def policy(target) = described_class.new(operator, target)

  def deleted_user
    create(:user).tap do |user|
      user.request_deletion!
      user.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute)
    end
  end

  it "lets an operator suspend a plain account, and one waiting out its deletion hold" do
    expect([ policy(create(:user)).suspend?, policy(create(:user).tap(&:request_deletion!)).suspend? ]).to eq([ true, true ])
  end

  it "never suspends an operator" do
    expect(policy(create(:user, :operator)).suspend?).to be(false)
  end

  it "neither suspends, reinstates nor unlocks a deleted account, a tombstone" do
    expect(policy(deleted_user)).to have_attributes(suspend?: false, unsuspend?: false, unlock?: false)
  end

  it "reinstates and unlocks a plain account" do
    expect(policy(create(:user))).to have_attributes(unsuspend?: true, unlock?: true)
  end
end
