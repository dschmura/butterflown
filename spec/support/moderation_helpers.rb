# frozen_string_literal: true

# The items the admins' screens handle, and the check that nobody else reaches them. The specs' cast is two admins, so
# another always decides what one is part of; an author; a member who raises things. See /docs/developer/moderation.
module ModerationHelpers
  def flag_on(flaggable, by:, reason: "It mocks a teacher by name.") = Flag.create!(flaggable: flaggable, flagger: by, reason: reason)

  # A removal request the admins answer, about one part.
  def admin_request_on(resource, by:, reason: "It names my brother.")
    RemovalRequest.create!(memory_resource: resource, requester: by, recipients: "admins", reason: reason)
  end

  # A role that runs the community's settings but not its members: an admin's helper who moderates nothing.
  def coordinator_in(community, first = "Rosa", last = "Vale")
    role = Role.create!(workspace: community, slug: "coordinator", name: "Coordinator", permissions: { "manage_settings" => true })
    person_in(community, first, last, role: role)
  end

  # Every route and verb answers someone who may not moderate as the app answers what isn't theirs, and changes nothing.
  # `requests` is a list of lambdas, each making one request; `state` reads what must not change.
  def expect_closed_to_everyone_but_the_admins(community, member:, requests:, state:)
    people = { guest: member_in(community, :viewer), member: member, coordinator: coordinator_in(community) }
    before_state = state.call

    answers = people.transform_values do |person|
      sign_in(person)
      requests.map { |request| answer_of { instance_exec(&request) } }
    end
    delete session_path
    signed_out = requests.map { |request| answer_of { instance_exec(&request) }.first(2) }

    expect(answers.values.uniq.size).to eq(1)
    expect(answers[:member].map(&:first)).to all(eq(302))
    expect(signed_out.uniq).to eq([ [ 302, new_session_url ] ])
    expect(state.call).to eq(before_state)
  end
end

RSpec.configure do |config|
  config.include ModerationHelpers, community_members: true
end
