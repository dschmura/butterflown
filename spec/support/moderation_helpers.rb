# frozen_string_literal: true

# The people the admins' screens are tested with, and the items they handle: two admins, so another always decides
# what one is part of; an author; a member who raises things. See /docs/developer/moderation.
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
end

RSpec.shared_context "with a moderation cast" do
  let(:community) { lakeside }
  let(:pat) { person_in(community, "Pat", "Lind", :admin) }
  let(:sam) { person_in(community, "Sam", "Hale", :admin) }
  let(:ana) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }
  let(:memory) { community_memory(community, ana, body: "The regatta, the year it rained.") }
  let(:words) { memory.resources.first }

  before { sam }
end

# Every route and verb answers someone who may not moderate as the app answers what isn't theirs, and changes nothing.
# `requests` is a list of lambdas, each making one request; `state` reads what must not change.
RSpec.shared_examples "closed to everyone but the admins" do |requests_name, state_name|
  it "answers a guest, a member, a coordinator alike on every route, the signed-out with the sign-in, changing nothing" do
    people = { guest: member_in(community, :viewer), member: ben, coordinator: coordinator_in(community) }
    before_state = send(state_name)

    answers = people.transform_values do |person|
      sign_in(person)
      send(requests_name).map { |request| answer_of { instance_exec(&request) } }
    end
    delete session_path
    signed_out = send(requests_name).map { |request| answer_of { instance_exec(&request) }.first(2) }

    expect(answers.values.uniq.size).to eq(1)
    expect(answers[:member].map(&:first)).to all(eq(302))
    expect(signed_out.uniq).to eq([ [ 302, new_session_url ] ])
    expect(send(state_name)).to eq(before_state)
  end
end

RSpec.configure do |config|
  config.include ModerationHelpers, community_members: true
end
