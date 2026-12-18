require "rails_helper"
require "rake"

RSpec.describe "users:recheck_gravatars" do
  before(:all) { RakeTasks.load_once }

  it "checks again each user marked as having no Gravatar, and leaves users who have one alone" do
    first, second = create_list(:user, 2)
    create(:user, :with_gravatar)

    expect { RakeTasks.invoke("users:recheck_gravatars") }
      .to have_enqueued_job(CheckGravatarJob).exactly(2).times
      .and have_enqueued_job(CheckGravatarJob).with(first).once
      .and have_enqueued_job(CheckGravatarJob).with(second).once
      .and output("Queued a Gravatar check for 2 users.\n").to_stdout
  end

  it "queues nothing when every user has a Gravatar" do
    create(:user, :with_gravatar)

    expect { RakeTasks.invoke("users:recheck_gravatars") }
      .to have_enqueued_job(CheckGravatarJob).exactly(0).times
      .and output("Queued a Gravatar check for 0 users.\n").to_stdout
  end
end
