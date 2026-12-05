require "rails_helper"

# Who may open a leave page, delete a reflection from an exit page, ask to delete an account, and answer the question
# signing in asks during the 30 days. /docs/developer/leaving
RSpec.describe "Leaving policies", community_members: true do
  after { Current.workspace = nil }

  describe "MembershipPolicy#leave?" do
    def leave?(user, membership) = MembershipPolicy.new(user, membership).leave?

    it "opens only your own place, while you hold it, in a community other than your own personal one" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      Current.workspace = community

      expect(leave?(ana, membership_of(ana, community))).to be(true)
      expect(leave?(ana, membership_of(ben, community))).to be(false)

      membership_of(ana, community).leave!
      expect(leave?(ana, membership_of(ana, community))).to be(false)

      expect(leave?(ben, membership_of(ben, community))).to be(true)
      ben.update!(personal_workspace_id: community.id)
      expect(leave?(ben, membership_of(ben, community))).to be(false)
    end
  end

  describe "ReflectionPolicy#delete_from_exit_page?" do
    def delete?(user, reflection) = ReflectionPolicy.new(user, reflection).delete_from_exit_page?

    it "lets a former member delete their own reflection, never someone else's, and never once removed for cause" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      memory = create(:memory, workspace: community, author: ben, visibility: "community")
      Current.workspace = community

      reflection = create(:memory_resource, memory: memory, contributor: ana, body: "I rowed that day.")
      expect(delete?(ana, reflection)).to be(false)

      membership_of(ana, community).leave!
      expect(delete?(ana, reflection)).to be(true)
      expect(delete?(ben, reflection)).to be(false)

      membership_of(ana, community).remove_for_cause!(by: person_in(community, "Pat", "Lee", :admin), reason: "Harassment.")
      expect(delete?(ana, reflection)).to be(false)
    end
  end

  describe "Settings::AccountDeletionPolicy" do
    def policy(user, record = user) = Settings::AccountDeletionPolicy.new(user, record)

    it "lets you ask for your own account once, and answer the question only while it waits" do
      community = lakeside
      ana = person_in(community, "Ana", "Ruiz")
      ben = person_in(community, "Ben", "Okafor")
      Current.workspace = community

      expect(policy(ana).create?).to be(true)
      expect(policy(ana, ben).create?).to be(false)
      expect(policy(ana).answer?).to be(false)

      ana.request_deletion!
      expect(policy(ana).create?).to be(false)
      expect(policy(ana).answer?).to be(true)
      expect(policy(ana, ben).answer?).to be(false)

      ana.complete_deletion!(now: 31.days.from_now)
      expect(policy(ana.reload).create?).to be(false)
      expect(policy(ana).answer?).to be(false)
    end
  end
end
