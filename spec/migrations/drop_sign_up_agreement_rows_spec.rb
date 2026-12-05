# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261205130000_drop_sign_up_agreement_rows"

RSpec.describe DropSignUpAgreementRows, community_members: true do
  def migrate(direction) = ActiveRecord::Migration.suppress_messages { described_class.new.public_send(direction) }

  def sign_up_row(user, at:)
    CodeOfConductAcceptance.connection.insert(
      "INSERT INTO code_of_conduct_acceptances (user_id, workspace_id, version, created_at) " \
      "VALUES (#{user.id}, NULL, '2026-11-30', '#{at.utc.to_fs(:db)}')"
    )
  end

  it "drops the sign-up rows and keeps each community agreement" do
    migrate(:down)
    since = 2.days.ago.change(usec: 0)
    agreed = create(:user, code_of_conduct_accepted_at: since)
    sign_up_row(agreed, at: 3.days.ago)
    joined = agreed.accept_code_of_conduct_in!(lakeside)

    migrate(:up)

    expect(CodeOfConductAcceptance.all).to contain_exactly(joined)
    expect(agreed.reload.code_of_conduct_accepted_at).to eq(since)
  end

  it "carries a sign-up agreement the backfill missed before dropping its row" do
    migrate(:down)
    first = 3.days.ago.change(usec: 0)
    missed = create(:user)
    sign_up_row(missed, at: first)
    sign_up_row(missed, at: 1.day.ago)

    migrate(:up)

    expect(missed.reload.code_of_conduct_accepted_at).to eq(first)
    expect(CodeOfConductAcceptance.where(user: missed)).to be_empty
  end

  it "then refuses an agreement with no community" do
    migrate(:down)
    migrate(:up)

    expect { CodeOfConductAcceptance.insert!({ user_id: create(:user).id, version: "2026-11-30", created_at: Time.current }) }
      .to raise_error(ActiveRecord::NotNullViolation)
  end
end
