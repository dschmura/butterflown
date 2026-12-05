require "rails_helper"

RSpec.describe RemovalRequestPolicy do
  after { Current.workspace = nil }

  def ask(to:, about:, requester:)
    RemovalRequest.create!(memory_resource: about, requester: requester, recipients: to, reason: "Please take it down")
  end

  def policy(user, request)
    described_class.new(user, request)
  end

  describe "#create?" do
    it "lets a member who sees the resource ask, but not its author" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      build = ->(user) { RemovalRequest.new(memory_resource: resource, requester: user, recipients: "admins", reason: "x") }

      expect(policy(requester, build.call(requester)).create?).to be(true)
      expect(policy(author, build.call(author)).create?).to be(false)
    end

    it "refuses a resource from another community than the one at hand" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      requester = create(:membership, workspace: community).user

      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: requester)
      theirs = create(:memory, workspace: elsewhere, visibility: "community").resources.first

      request = RemovalRequest.new(memory_resource: theirs, requester: requester, recipients: "admins", reason: "x")

      expect(policy(requester, request).create?).to be(false)
    end

    it "refuses, without raising, a resource that doesn't exist" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      requester = create(:membership, workspace: community).user

      record = RemovalRequest.new(memory_resource_id: 0, requester: requester, recipients: "admins", reason: "x")

      expect(described_class.new(requester, record).create?).to be(false)
    end

    it "refuses asking in someone else's name" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      onlooker = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = RemovalRequest.new(memory_resource: resource, requester: onlooker, recipients: "admins", reason: "x")

      expect(policy(requester, request).create?).to be(false)
    end
  end

  describe "#decide?" do
    it "lets the author answer a request sent only to them" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      onlooker = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "author", about: resource, requester:)

      expect([ author, admin, onlooker ].map { |user| policy(user, request).decide? }).to eq([ true, false, false ])
    end

    it "still lets the author answer once the resource is gone" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "author", about: resource, requester:)
      resource.memory.destroy!

      expect(policy(author, request.reload).decide?).to be(true)
    end

    it "leaves a request that reaches the admins to the admins" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "admins", about: resource, requester:)

      expect([ author, admin ].map { |user| policy(user, request).decide? }).to eq([ false, true ])
    end

    it "keeps a blocked admin out while another admin is clear" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      sage = create(:membership, :admin, workspace: community).user
      Block.create!(workspace: community, blocker: requester, blocked: admin)
      request = ask(to: "admins", about: resource, requester:)

      expect([ admin, sage ].map { |user| policy(user, request).decide? }).to eq([ false, true ])
    end

    it "refuses a request already answered" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "admins", about: resource, requester:).tap { |r| r.decide!("kept", by: admin) }

      expect(policy(admin, request).decide?).to be(false)
    end
  end

  describe "#hide_now? and #relay?" do
    it "lets a handling admin hide at once, but not the author" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "admins", about: resource, requester:)

      expect([ admin, author ].map { |user| policy(user, request).hide_now? }).to eq([ true, false ])
    end

    it "lets a handling admin relay an anonymous memory's request, once" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user

      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true).resources.first
      request = ask(to: "admins", about: anonymous, requester:)

      expect([ admin, author ].map { |user| policy(user, request).relay? }).to eq([ true, false ])
      request.relay!(by: admin)
      expect(policy(admin, request).relay?).to be(false)
    end

    it "has nothing to relay on a memory with its author's name on it" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      expect(policy(admin, ask(to: "admins", about: resource, requester:)).relay?).to be(false)
    end
  end

  describe "#escalate?" do
    it "lets the requester take a kept answer to the admins, and nobody else" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "author", about: resource, requester:).tap { |r| r.decide!("kept", by: author) }

      expect([ requester, author, admin ].map { |user| policy(user, request).escalate? }).to eq([ true, false, false ])
    end

    it "waits for an answer or 3 days of silence, to the second" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "author", about: resource, requester:)
      due = request.due_at

      allowed = [ due - 1.second, due, due + 1.second ].map { |moment| travel_to(moment, with_usec: true) { policy(requester, request).escalate? } }

      expect(allowed).to eq([ false, true, true ])
    end
  end

  describe "#see_author_history?" do
    it "lets the admins handling it read what the author said, once it reached them, and nobody else" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      onlooker = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "author", about: resource, requester:).tap { |r| r.decide!("kept", by: author, note: "Mine to keep") }
      expect(policy(admin, request).see_author_history?).to be(false)

      routed_away = create(:membership, :admin, workspace: community).user
      Block.create!(workspace: community, blocker: requester, blocked: routed_away)
      request.escalate!(by: requester)

      expect([ admin, routed_away, requester, author, onlooker ].map { |user| policy(user, request).see_author_history? })
        .to eq([ true, false, false, false, false ])
    end
  end

  describe "an operator" do
    it "answers a request involving the only admin, from outside the community" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      requester = create(:membership, workspace: community).user
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      theirs = create(:memory, workspace: community, author: admin, visibility: "community").resources.first
      request = ask(to: "admins", about: theirs, requester:)
      Current.workspace = nil

      expect(policy(operator, request)).to have_attributes(decide?: true, hide_now?: true)
    end

    it "has nothing to answer while an admin can" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      admin

      expect(policy(operator, ask(to: "admins", about: resource, requester:)).decide?).to be(false)
    end
  end

  it "keeps an admin answering only from inside their own community" do
    community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    requester = create(:membership, workspace: community).user
    resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

    request = ask(to: "admins", about: resource, requester:)
    Current.workspace = create(:membership, workspace: create(:workspace), user: admin).workspace

    expect(policy(admin, request).decide?).to be(false)
  end

  describe "someone who hid the memory for themselves" do
    it "can still ask for one of its resources to be removed" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      resource.memory.hide_for!(requester)

      expect(policy(requester, RemovalRequest.new(memory_resource: resource, requester: requester, recipients: "admins", reason: "x")).create?).to be(true)
    end

    it "as an admin, can still decide a request about it" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "admins", about: resource, requester:)
      resource.memory.hide_for!(admin)

      expect(policy(admin, request)).to have_attributes(decide?: true, hide_now?: true)
    end
  end

  describe "#show?" do
    it "shows a request to the person who asked and the author it went to, never anyone else" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      onlooker = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      request = ask(to: "author", about: resource, requester:)

      expect(described_class.new(requester, request).show?).to be(true)
      expect(described_class.new(author, request).show?).to be(true)
      expect(described_class.new(onlooker, request).show?).to be(false)
      expect(described_class.new(admin, request).show?).to be(false)

      to_admins = RemovalRequest.create!(memory_resource: resource, requester: onlooker, recipients: "admins", reason: "Please.")
      expect(described_class.new(author, to_admins).show?).to be(false)
    end

    it "shows an anonymous memory's request to its author only once relayed, and never lets them decide it" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      onlooker = create(:membership, workspace: community).user

      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true).resources.first
      request = ask(to: "author", about: anonymous, requester:)
      expect(described_class.new(author, request).show?).to be(false)

      request.relay!(by: admin)

      expect(described_class.new(author, request)).to have_attributes(show?: true, decide?: true)
      expect(described_class.new(onlooker, request).decide?).to be(false)
      expect(described_class.new(requester, request).decide?).to be(false)

      request.answer_relayed!("kept", by: author, note: "Mine.")
      expect(described_class.new(author, request)).to have_attributes(show?: true, decide?: false)
      expect(described_class.new(admin, request).decide?).to be(true)
    end

    it "refuses someone the author blocked, and someone removed for cause" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      requester = create(:membership, workspace: community).user
      onlooker = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      Block.create!(workspace: community, blocker: author, blocked: onlooker)
      expect(described_class.new(onlooker, RemovalRequest.new(memory_resource: resource, requester: onlooker)).create?).to be(false)

      community.memberships.find_by!(user: requester).remove_for_cause!(by: admin, reason: "Harassment.")
      expect(described_class.new(requester, RemovalRequest.new(memory_resource: resource, requester: requester)).create?).to be(false)
    end
  end
end
