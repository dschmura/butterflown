require "rails_helper"

RSpec.describe Operations::UserPolicy do
  def policy(target, operator:) = described_class.new(operator, target)

  def deleted_user
    create(:user).tap do |user|
      user.request_deletion!
      user.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute)
    end
  end

  it "lets an operator suspend a plain account, and one waiting out its deletion hold" do
    operator = create(:user, :operator)

    expect([ policy(create(:user), operator:).suspend?, policy(create(:user).tap(&:request_deletion!), operator:).suspend? ]).to eq([ true, true ])
  end

  it "never suspends an operator" do
    operator = create(:user, :operator)

    expect(policy(create(:user, :operator), operator:).suspend?).to be(false)
  end

  it "neither suspends, reinstates nor unlocks a deleted account, a tombstone" do
    operator = create(:user, :operator)

    expect(policy(deleted_user, operator:)).to have_attributes(suspend?: false, unsuspend?: false, unlock?: false)
  end

  it "reinstates and unlocks a plain account" do
    operator = create(:user, :operator)

    expect(policy(create(:user), operator:)).to have_attributes(unsuspend?: true, unlock?: true)
  end
end
