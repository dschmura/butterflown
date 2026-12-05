require "rails_helper"

RSpec.describe RemovalRequest, type: :model do
  # A shared memory by Juniper, someone who will ask(about: resource, by: requester) for its removal, an onlooker and an admin.
  def cast
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community, user: create(:user, first_name: "Juniper")).user
    requester = create(:membership, workspace: community).user
    onlooker = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    { community:, admin:, author:, requester:, onlooker:, memory:, resource: memory.resources.first }
  end

  def anonymous_resource(community, author)
    create(:memory, workspace: community, author: author, visibility: "community", anonymous: true).resources.first
  end

  def ask(about:, by:, to: "admins", reason: "It shows my house number", hide_from_me: true)
    RemovalRequest.create!(memory_resource: about, requester: by, recipients: to, reason: reason, hide_from_me: hide_from_me)
  end

  describe "asking" do
    it "starts a 3-day clock" do
      cast => { requester:, resource: }

      freeze_time do
        expect(ask(about: resource, by: requester).due_at).to eq(3.days.from_now)
      end
    end

    it "needs a reason" do
      cast => { requester:, resource: }

      expect { ask(about: resource, by: requester, reason: " ") }.to raise_error(ActiveRecord::RecordInvalid) { |error| expect(error.record.errors).to be_added(:reason, :blank) }
    end

    it "is open to anyone who can see the resource, and no one else" do
      cast => { community:, author:, requester: }

      private_resource = create(:memory, workspace: community, author: author, visibility: "only_me").resources.first

      expect { ask(by: requester, about: private_resource) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "isn't for your own resource; you change or remove it yourself" do
      cast => { author:, resource: }

      expect { ask(about: resource, by: author) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "is one request per person per resource" do
      cast => { author:, requester:, resource: }

      ask(about: resource, by: requester, hide_from_me: false)

      expect { ask(about: resource, by: requester, to: "author") }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "sends a request about an anonymous memory through the admins, whoever the requester picked" do
      cast => { community:, author:, requester: }

      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      request = ask(by: requester, to: "author", about: anonymous.resources.first)

      expect(request).to have_attributes(recipients: "admins", reaches_author?: false)
    end

    it "keeps its reason encrypted at rest" do
      cast => { requester:, resource: }

      request = ask(about: resource, by: requester)

      raw = RemovalRequest.connection.select_value("SELECT reason FROM removal_requests WHERE id = #{request.id}")
      expect(raw).not_to include("house number")
    end
  end

  describe "the requester" do
    it "stops seeing the resource at once, while everyone else still sees it" do
      cast => { requester:, onlooker:, resource: }

      ask(about: resource, by: requester)

      expect(MemoryResource.visible_to(requester)).not_to include(resource)
      expect(MemoryResource.visible_to(onlooker)).to include(resource)
    end

    it "still doesn't see it once the request is answered" do
      cast => { admin:, requester:, resource: }

      ask(about: resource, by: requester, to: "admins").decide!("kept", by: admin)

      expect(MemoryResource.visible_to(requester)).not_to include(resource)
    end

    it "finds the outcome among their own requests" do
      cast => { admin:, requester:, resource: }

      ask(about: resource, by: requester, to: "admins").decide!("changed", by: admin)

      expect(RemovalRequest.made_by(requester).sole).to have_attributes(outcome: "changed")
    end
  end

  describe "who sees \"removal requested\"" do
    it "shows a request to the admins to the admins and the author, and to nobody else" do
      cast => { admin:, author:, requester:, onlooker:, resource: }

      ask(about: resource, by: requester, to: "admins")

      expect([ author, admin, onlooker ].map { |viewer| resource.removal_requested_for?(viewer) }).to eq([ true, true, false ])
    end

    it "shows a request to the author only to the author" do
      cast => { admin:, author:, requester:, resource: }

      ask(about: resource, by: requester, to: "author")

      expect([ author, admin ].map { |viewer| resource.removal_requested_for?(viewer) }).to eq([ true, false ])
    end

    it "stops showing it once answered" do
      cast => { admin:, requester:, resource: }

      ask(about: resource, by: requester, to: "admins").decide!("kept", by: admin)

      expect(resource.removal_requested_for?(admin)).to be(false)
    end

    it "shows an anonymous memory's request to its author only once an admin relays it" do
      cast => { community:, admin:, author:, requester: }

      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true).resources.first
      request = ask(by: requester, about: anonymous)
      expect(anonymous.removal_requested_for?(author)).to be(false)

      request.relay!(by: admin)

      expect(anonymous.removal_requested_for?(author)).to be(true)
    end
  end

  describe "a relayed request, answered by the anonymous author" do
    # A request about an anonymous memory, relayed by an admin to its author.
    def relayed
      cast.tap do |relayed|
        relayed[:anonymous] = anonymous_resource(relayed[:community], relayed[:author])
        relayed[:request] = ask(about: relayed[:anonymous], by: relayed[:requester]).tap { |asked| asked.relay!(by: relayed[:admin]) }
      end
    end

    it "awaits the author's answer only once relayed, and only until they give it" do
      cast => { community:, admin:, author:, requester: }

      waiting = ask(about: anonymous_resource(community, author), by: requester)
      expect(waiting).not_to be_awaiting_relayed_answer
      waiting.relay!(by: admin)
      expect(waiting).to be_awaiting_relayed_answer
    end

    it "removes it at the author's word, without naming them on the request or in the log" do
      relayed => { author:, anonymous:, request: }

      request.answer_relayed!("removed", by: author)

      expect(request.reload).to have_attributes(outcome: "removed", decided_by: nil, recipients: "admins")
      expect(anonymous.reload).to be_hidden
      expect(ActivityLog.where(trackable: request).order(:id).last).to have_attributes(actor_id: nil, action: "removal_request.decided")
    end

    it "keeps it with a note and hands it back to the admins, who still decide" do
      relayed => { admin:, author:, request: }

      request.answer_relayed!("kept", by: author, note: "It's my own family.")

      expect(request.reload).to have_attributes(outcome: nil, decided_at: nil, recipients: "admins", author_note: "It's my own family.")
      expect(request).to be_open
      expect(request).not_to be_awaiting_relayed_answer
      expect(request.author_history).to have_attributes(answer: "kept", note: "It's my own family.")
      expect { request.answer_relayed!("removed", by: author) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      request.decide!("removed", by: admin)
      expect(request.reload.outcome).to eq("removed")
    end

    it "takes an answer from nobody but the author, and nothing but keep or remove" do
      relayed => { community:, author:, requester:, onlooker:, request: }

      expect { request.answer_relayed!("removed", by: onlooker) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect { request.answer_relayed!("changed", by: author) }.to raise_error(ArgumentError)
      unrelayed = ask(about: anonymous_resource(community, author), by: requester)
      expect { unrelayed.answer_relayed!("removed", by: author) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect(request.reload.outcome).to be_nil
    end
  end

  describe "the two routes" do
    it "takes only the author or the admins" do
      cast => { requester:, resource: }

      expect { ask(about: resource, by: requester, to: "both") }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "the 3-day clock, at its edge" do
    it "lets the requester take it on from the moment the 3 days are up, not a second before" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author")
      due = request.due_at

      expect([ due - 1.second, due, due + 1.second ].map { |moment| request.escalatable?(now: moment) }).to eq([ false, true, true ])
    end

    it "counts a request overdue from the moment the 3 days are up" do
      cast => { requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      due = request.due_at

      expect([ due - 1.second, due, due + 1.second ].map { |moment| RemovalRequest.overdue(now: moment).include?(request) })
        .to eq([ false, true, true ])
    end
  end

  describe "an anonymous memory's hidden author" do
    # Someone else's perspective on an anonymous memory.
    def perspective_on_anonymous
      cast.tap do |cast|
        cast[:anonymous] = create(:memory, workspace: cast[:community], author: cast[:author], visibility: "community", anonymous: true)
        cast[:perspective] = create(:memory_resource, memory: cast[:anonymous], contributor: cast[:onlooker])
      end
    end

    it "is part of a request about someone else's perspective on it, so an admin they blocked is routed around" do
      perspective_on_anonymous => { community:, admin:, author:, requester:, perspective: }
      sage = create(:membership, :admin, workspace: community).user
      Block.create!(workspace: community, blocker: author, blocked: admin)

      request = ask(about: perspective, by: requester)

      expect([ admin, sage ].map { |user| request.handled_by?(user) }).to eq([ false, true ])
    end

    it "stays part of it once the memory is gone" do
      perspective_on_anonymous => { author:, requester:, anonymous:, perspective: }
      request = ask(about: perspective, by: requester)

      anonymous.destroy!

      expect(request.reload.involved).to include(author)
    end
  end

  describe "taking it to the admins" do
    it "lets the requester take it on once the author answers kept" do
      cast => { admin:, author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author").tap { |r| r.decide!("kept", by: author) }

      freeze_time do
        request.escalate!(by: requester)

        expect(request.reload).to have_attributes(recipients: "admins", open?: true, outcome: nil, decided_by: nil,
          escalated_at: Time.current, due_at: 3.days.from_now)
      end
      expect(request.handled_by?(admin)).to be(true)
    end

    it "lets the requester take it on once the author has been silent for 3 days" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author")

      travel(3.days + 1.minute) { request.escalate!(by: requester) }

      expect(request.reload).to have_attributes(recipients: "admins", open?: true)
    end

    it "waits out the 3 days, and doesn't reopen a removed or changed answer" do
      cast => { author:, requester:, onlooker:, resource: }

      waiting = ask(about: resource, by: requester, to: "author")
      removed = ask(about: resource, to: "author", by: onlooker).tap { |r| r.decide!("removed", by: author) }

      expect(waiting.escalatable?).to be(false)
      travel(4.days) { expect(removed.escalatable?).to be(false) }
      expect { waiting.escalate!(by: requester) }.to raise_error(RemovalRequest::NotEscalatable)
    end

    it "is the requester's step alone" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author").tap { |r| r.decide!("kept", by: author) }

      expect { request.escalate!(by: author) }.to raise_error(RemovalRequest::NotEscalatable)
    end

    it "keeps the author's kept, its date and their note, for the admins to read as its history" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author")
      asked_at = request.created_at
      kept_at = travel(1.day) do
        request.decide!("kept", by: author, note: "It's my own front door, not theirs")
        Time.current
      end

      travel(2.days) { request.escalate!(by: requester) }

      expect(request.reload.author_history).to have_attributes(asked_at: asked_at, answer: "kept",
        answered_at: be_within(1.second).of(kept_at), note: "It's my own front door, not theirs")
    end

    it "shows the author's silence when the 3 days ran out, with no answer and no note" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author")

      travel(3.days + 1.minute) { RemovalRequest.find(request.id).escalate_overdue! }

      expect(request.reload.author_history).to have_attributes(asked_at: request.created_at, answer: "no answer",
        answered_at: nil, note: nil)
    end

    it "has no author history when it went straight to the admins" do
      cast => { requester:, resource: }

      expect(ask(about: resource, by: requester).author_history).to be_nil
    end

    it "keeps the author's note encrypted at rest" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author").tap { |r| r.decide!("kept", by: author, note: "My own front door") }

      raw = RemovalRequest.connection.select_value("SELECT author_note FROM removal_requests WHERE id = #{request.id}")
      expect(raw).to be_present
      expect(raw).not_to include("front door")
      expect(request.reload.author_note).to eq("My own front door")
    end

    it "keeps no note with the author's removed, or with an admin's kept" do
      cast => { community:, admin:, author:, requester:, onlooker:, resource: }

      removed = ask(about: resource, by: requester, to: "author").tap { |r| r.decide!("removed", by: author, note: "Fine, gone") }
      other = create(:memory, workspace: community, author: author, visibility: "community").resources.first
      by_admins = ask(about: other, by: onlooker).tap { |r| r.decide!("kept", by: admin, note: "Nothing wrong") }

      expect([ removed, by_admins ].map { |request| request.reload.author_note }).to eq([ nil, nil ])
    end

    it "happens once, and is logged where only admins read it" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author").tap { |r| r.decide!("kept", by: author) }
      request.escalate!(by: requester)

      expect(request.escalatable?).to be(false)
      expect(ActivityLog.where(trackable: request, action: "removal_request.escalated")).to exist
    end
  end

  describe "the requester's own hide" do
    it "is on unless they untick it" do
      cast => { requester:, onlooker:, resource: }

      ask(about: resource, by: requester, to: "admins")
      followed = ask(about: resource, to: "admins", by: onlooker, hide_from_me: false)

      expect(MemoryResource.visible_to(requester)).not_to include(resource)
      expect(MemoryResource.visible_to(onlooker)).to include(followed.memory_resource)
    end

    it "lasts past a kept answer, until they take it off" do
      cast => { admin:, requester:, resource: }

      ask(about: resource, by: requester, to: "admins").decide!("kept", by: admin)

      resource.show_again_to!(requester)

      expect(MemoryResource.visible_to(requester)).to include(resource)
    end

    it "lets someone who already hid it for themselves still ask(about: resource, by: requester)" do
      cast => { requester:, resource: }

      resource.hide_for!(requester)

      expect { ask(about: resource, by: requester, to: "admins") }.not_to raise_error
    end
  end

  describe "#decide!" do
    it "records who answered, when, and how" do
      cast => { admin:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")

      freeze_time do
        request.decide!("removed", by: admin)

        expect(request.reload).to have_attributes(outcome: "removed", decided_by: admin, decided_at: Time.current, open?: false)
      end
    end

    it "takes a removed resource out of everyone's sight but its author's" do
      cast => { admin:, author:, requester:, onlooker:, resource: }

      ask(about: resource, by: requester, to: "admins").decide!("removed", by: admin)

      expect(MemoryResource.visible_to(onlooker)).not_to include(resource)
      expect(MemoryResource.visible_to(author)).to include(resource)
    end

    it "brings back a resource hidden urgently when the answer is kept" do
      cast => { admin:, requester:, onlooker:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      request.hide_now!(by: admin)
      expect(MemoryResource.visible_to(onlooker)).not_to include(resource)

      request.decide!("kept", by: admin)

      expect(MemoryResource.visible_to(onlooker)).to include(resource)
    end

    it "doesn't bring back a resource another request had removed" do
      cast => { admin:, requester:, onlooker:, resource: }

      first = ask(about: resource, by: requester, to: "admins")
      second = ask(about: resource, to: "admins", by: onlooker)
      second.hide_now!(by: admin)
      first.decide!("removed", by: admin)

      second.decide!("kept", by: admin)

      expect(resource.reload).to be_hidden
    end

    it "logs the decision where only admins read it, without the reason" do
      cast => { community:, admin:, requester:, resource: }

      ask(about: resource, by: requester, to: "admins").decide!("removed", by: admin)

      entry = ActivityLog.find_by!(action: "removal_request.decided")
      expect(entry).to have_attributes(visibility: "admin", workspace_id: community.id)
      expect(entry.metadata).to include("outcome" => "removed", "decided_by" => admin.id)
      expect(entry.metadata.to_s).not_to include("house number")
    end

    it "refuses the author's answer once the request was taken to the admins, even from a copy read before" do
      cast => { author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author")
      stale = RemovalRequest.find(request.id)
      travel(3.days + 1.second) { request.escalate!(by: requester) }

      expect { stale.decide!("kept", by: author) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect(request.reload).to be_open
    end

    it "refuses an answer, hide or relay from anyone it isn't routed to" do
      cast => { admin:, author:, requester:, onlooker:, resource: }

      request = ask(about: resource, by: requester, to: "admins")

      expect { request.decide!("removed", by: onlooker) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect { request.decide!("kept", by: author) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect { request.hide_now!(by: onlooker) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect { request.relay!(by: onlooker) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
      expect(request.reload).to have_attributes(open?: true, hid_at: nil)
    end

    it "refuses an admin's answer to a request sent only to the author" do
      cast => { admin:, author:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "author")

      expect { request.decide!("removed", by: admin) }.to raise_error(RemovalRequest::NotTheirsToAnswer)
    end

    it "answers only once" do
      cast => { admin:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      request.decide!("kept", by: admin)

      expect { request.decide!("removed", by: admin) }.to raise_error(RemovalRequest::AlreadyDecided)
    end

    it "refuses an outcome that isn't removed, changed or kept" do
      cast => { admin:, requester:, resource: }

      expect { ask(about: resource, by: requester, to: "admins").decide!("ignored", by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "#hide_now!" do
    it "hides the resource from everyone but its author at once, and logs it" do
      cast => { admin:, author:, requester:, onlooker:, resource: }

      ask(about: resource, by: requester, to: "admins").hide_now!(by: admin)

      expect(MemoryResource.visible_to(onlooker)).not_to include(resource)
      expect(MemoryResource.visible_to(author)).to include(resource)
      expect(ActivityLog.find_by!(action: "removal_request.hidden")).to have_attributes(visibility: "admin")
    end
  end

  describe ".overdue" do
    it "finds open requests past their 3 days" do
      cast => { admin:, requester:, onlooker:, resource: }

      late = ask(about: resource, by: requester, to: "admins")
      answered = ask(about: resource, to: "admins", by: onlooker).tap { |request| request.decide!("kept", by: admin) }

      expect(RemovalRequest.overdue(now: 3.days.from_now + 1.minute)).to contain_exactly(late)
      expect(RemovalRequest.overdue(now: 2.days.from_now)).to be_empty
      expect(answered).not_to be_open
    end
  end

  describe "what it can be about" do
    it "takes its community from the resource, whatever it was given" do
      cast => { community:, requester:, resource: }

      request = RemovalRequest.create!(memory_resource: resource, requester: requester, recipients: "admins",
        reason: "x", workspace: create(:workspace))

      expect(request.workspace).to eq(community)
    end

    it "answers a resource that doesn't exist exactly as one they can't see, so ids can't be probed" do
      cast => { community:, author:, requester: }

      unseen = create(:memory, workspace: community, author: author, visibility: "only_me").resources.first
      errors = [ unseen.id, MemoryResource.maximum(:id) + 1 ].map do |id|
        RemovalRequest.new(memory_resource_id: id, requester: requester, recipients: "admins", reason: "x")
          .tap(&:validate).errors.details[:memory_resource]
      end

      expect(errors).to all(eq([ { error: :not_visible } ]))
    end
  end

  describe "hiding, once decided" do
    it "refuses an urgent hide once the request is answered, even from a copy read before" do
      cast => { admin:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      stale = RemovalRequest.find(request.id)
      request.decide!("kept", by: admin)

      expect { stale.hide_now!(by: admin) }.to raise_error(RemovalRequest::AlreadyDecided)
      expect(resource.reload).not_to be_hidden
    end

    it "refuses a relay once the request is answered" do
      cast => { admin:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      stale = RemovalRequest.find(request.id)
      request.decide!("kept", by: admin)

      expect { stale.relay!(by: admin) }.to raise_error(RemovalRequest::AlreadyDecided)
    end

    it "keeps a resource hidden while another open request still hides it" do
      cast => { admin:, requester:, onlooker:, resource: }

      first = ask(about: resource, by: requester, to: "admins")
      second = RemovalRequest.create!(memory_resource: resource, requester: onlooker, recipients: "admins", reason: "x")
      [ first, second ].each { |request| request.hide_now!(by: admin) }

      first.decide!("kept", by: admin)
      expect(resource.reload).to be_hidden

      second.decide!("kept", by: admin)
      expect(resource.reload).not_to be_hidden
    end

    it "keeps a resource hidden while an open flag still hides it" do
      cast => { admin:, requester:, onlooker:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      flag = Flag.create!(flaggable: resource, flagger: onlooker, reason: "x")
      [ request, flag ].each { |item| item.hide_now!(by: admin) }

      request.decide!("kept", by: admin)

      expect(resource.reload).to be_hidden
    end
  end

  describe "bringing back" do
    it "isn't held back by an open flag that never hid it" do
      cast => { admin:, requester:, onlooker:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      Flag.create!(flaggable: resource, flagger: onlooker, reason: "x")
      request.hide_now!(by: admin)

      request.decide!("kept", by: admin)

      expect(resource.reload).not_to be_hidden
    end
  end

  describe "the audit row" do
    it "rolls the decision back when its audit row can't be written" do
      cast => { admin:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

      expect { request.decide!("removed", by: admin) }.to raise_error(ActiveRecord::ActiveRecordError)
      expect(request.reload).to be_open
      expect(resource.reload).not_to be_hidden
    end

    it "rolls an urgent hide back when its audit row can't be written" do
      cast => { admin:, requester:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

      expect { request.hide_now!(by: admin) }.to raise_error(ActiveRecord::ActiveRecordError)
      expect(resource.reload).not_to be_hidden
    end
  end

  describe "when its resource is gone" do
    it "stays, still knowing whose resource it was and whether anonymously" do
      cast => { admin:, author:, requester:, memory:, resource: }

      request = ask(about: resource, by: requester, to: "admins").tap { |r| r.decide!("removed", by: admin) }

      memory.destroy!

      expect(request.reload).to have_attributes(memory_resource: nil, resource_author: author, anonymous: false, outcome: "removed")
    end

    it "can still be answered" do
      cast => { admin:, requester:, memory:, resource: }

      request = ask(about: resource, by: requester, to: "admins")
      memory.destroy!

      expect { request.reload.decide!("kept", by: admin) }.to change { request.reload.open? }.to(false)
    end
  end
end
