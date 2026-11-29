# frozen_string_literal: true

# `community_member(:admin, preset: "reader")` adds a member to the example's `community` and returns the user;
# `member_in(community, :admin)` does the same for a community the example names, such as `lakeside`.
module CommunityMemberHelpers
  def community_member(*traits, **attrs)
    member_in(community, *traits, **attrs)
  end

  def member_in(community, *traits, **attrs)
    create(:membership, *traits, workspace: community, **attrs).user
  end

  # A community with room, anonymous posting on and an accent of its own.
  def lakeside(**attrs)
    create(:workspace, name: "Lakeside School", max_members: 30, anonymous_posting: true, primary_color: 160, **attrs)
  end
end

RSpec.configure do |config|
  config.include CommunityMemberHelpers, community_members: true
end
