require "rails_helper"

RSpec.describe "Session, blocked sender and notification dialogs keep their id between renders", type: :request do
  it "for each other session, and for signing them all out" do
    user = sign_in_new_user
    2.times { user.sessions.create!(ip_address: "203.0.113.7", user_agent: "Firefox") }

    expect_the_same_dialogs_twice settings_sessions_path, count: 3
  end

  it "for each blocked sender" do
    user = sign_in_new_user
    create_list(:invitation_block, 2, email: user.email_address)

    expect_the_same_dialogs_twice settings_invitation_blocks_path, count: 2
  end

  it "for marking every notification read" do
    sign_in_new_user

    expect_the_same_dialogs_twice settings_notifications_path, count: 1
  end
end
