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

  # A member with a name of their own, for pages that list or show names.
  def person_in(community, first, last, *traits, **attrs)
    member_in(community, *traits, user: create(:user, first_name: first, last_name: last), **attrs)
  end

  def membership_of(user, community) = community.memberships.find_by!(user: user)

  # The community's owner, so a member can leave without being its only one.
  def owner_in(community, first = "Pat", last = "Lee") = person_in(community, first, last, :owner)

  # Another community the given people all belong to.
  def community_with(*people, name: "Northside Choir")
    create(:workspace, name: name).tap { |other| people.each { |person| create(:membership, workspace: other, user: person) } }
  end

  # A block made in another community both belong to, ticked for every community they share.
  def block_in_every_community(blocker, blocked)
    Block.create!(workspace: community_with(blocker, blocked), blocker: blocker, blocked: blocked, everywhere: true)
  end

  # A community with room, anonymous posting on and an accent of its own.
  def lakeside(**attrs)
    create(:workspace, name: "Lakeside School", max_members: 30, anonymous_posting: true, primary_color: 160, **attrs)
  end
end

RSpec.configure do |config|
  config.include CommunityMemberHelpers, community_members: true
end
