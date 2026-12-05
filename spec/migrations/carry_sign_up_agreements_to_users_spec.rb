# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261205120000_carry_sign_up_agreements_to_users"

RSpec.describe CarrySignUpAgreementsToUsers, community_members: true do
  def carry = ActiveRecord::Migration.suppress_messages { described_class.new.up }

  it "copies the earliest sign-up agreement to the user, and leaves a community agreement out of it" do
    agreed = create(:user)
    first = 3.days.ago.change(usec: 0)
    CodeOfConductAcceptance.create!(user: agreed, created_at: first)
    CodeOfConductAcceptance.create!(user: agreed, created_at: 1.day.ago)
    joined_only = create(:user)
    joined_only.accept_code_of_conduct_in!(lakeside)

    carry

    expect(agreed.reload.code_of_conduct_accepted_at).to eq(first)
    expect(joined_only.reload.code_of_conduct_accepted_at).to be_nil
  end

  it "keeps an agreement the user already has, so running it twice changes nothing" do
    since = 1.hour.ago.change(usec: 0)
    user = create(:user, code_of_conduct_accepted_at: since)
    CodeOfConductAcceptance.create!(user: user, created_at: 2.days.ago)

    2.times { carry }

    expect(user.reload.code_of_conduct_accepted_at).to eq(since)
  end
end
