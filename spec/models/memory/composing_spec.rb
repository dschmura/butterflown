require "rails_helper"

RSpec.describe Memory, "composed by its author", :photos, community_members: true do
  def written(body) = { kind: "written_reflection", body: body }

  def post(community, author, people: [], **attrs)
    community.post_memory(author: author, resources: [ written("Words.") ], person_ids: people.map(&:id), **attrs)
  end

  describe "sharing with specific people" do
    it "names the people chosen, saved with the memory" do
      community = lakeside
      author = member_in(community)
      ana = member_in(community)
      ben = member_in(community)

      memory = post(community, author, people: [ ana, ben ], visibility: "specific_people")

      expect(memory).to be_persisted
      expect(Memory.visible_to(ana).exists?(memory.id)).to be(true)
      expect(Memory.visible_to(member_in(community)).exists?(memory.id)).to be(false)
      expect(memory.person_ids).to contain_exactly(ana.id, ben.id)
    end

    it "asks for at least one person when shared with specific people" do
      community = lakeside

      memory = post(community, member_in(community), visibility: "specific_people")

      expect(memory).not_to be_persisted
      expect(memory.errors).to be_added(:person_ids, :blank)
    end

    it "changes who is named: adds the new, lets go of the rest" do
      community = lakeside
      author = member_in(community)
      ana = member_in(community)
      ben = member_in(community)
      cleo = member_in(community)
      memory = post(community, author, people: [ ana, ben ], visibility: "specific_people")

      memory.update!(person_ids: [ ben.id, cleo.id ])

      expect(memory.reload.person_ids).to contain_exactly(ben.id, cleo.id)
      expect(Memory.visible_to(ana).exists?(memory.id)).to be(false)
    end

    it "refuses someone the author blocked, and names someone who blocked them without a word about it" do
      community = lakeside
      author = member_in(community)
      blocked_by_author = member_in(community)
      blocking_author = member_in(community)
      Block.create!(workspace: community, blocker: author, blocked: blocked_by_author)
      Block.create!(workspace: community, blocker: blocking_author, blocked: author)

      refused = post(community, author, people: [ blocked_by_author ], visibility: "specific_people")
      named = post(community, author, people: [ blocking_author ], visibility: "specific_people")

      expect(refused).not_to be_persisted
      expect(refused.accesses.first.errors).to be_added(:user, :blocked_by_you)
      expect(named).to be_persisted
    end

    it "refuses the author themselves, and anyone missing, as for someone who isn't a member" do
      community = lakeside
      author = member_in(community)

      yourself = post(community, author, people: [ author ], visibility: "specific_people")
      nobody = community.post_memory(author: author, resources: [ written("Words.") ], person_ids: [ 0 ], visibility: "specific_people")

      expect(yourself.accesses.first.errors).to be_added(:user, :the_author)
      expect(nobody.accesses.first.errors.details[:user]).to eq([ { error: :not_a_member } ])
    end

    it "lets the names go when it is shared any other way, so they never come back on their own" do
      community = lakeside
      author = member_in(community)
      friend = member_in(community)
      memory = post(community, author, people: [ friend ], visibility: "specific_people")

      memory.update!(visibility: "only_me")
      memory.update!(visibility: "specific_people")

      expect(memory.reload.person_ids).to eq([])
      expect(Memory.visible_to(friend).exists?(memory.id)).to be(false)
    end
  end

  describe "the people the author may name" do
    it "are the community's current members, less the author and anyone they blocked, as the member list shows them" do
      community = lakeside
      author = member_in(community)
      friend = member_in(community)
      guest = member_in(community, :viewer)
      blocked = member_in(community)
      blocker = member_in(community)
      member_in(community, :deactivated)
      Block.create!(workspace: community, blocker: author, blocked: blocked)
      elsewhere = lakeside
      [ author, blocker ].each { |person| create(:membership, workspace: elsewhere, user: person) }
      Block.create!(workspace: elsewhere, blocker: blocker, blocked: author, everywhere: true)
      member_in(lakeside)

      expect(community.people_to_name(by: author)).to contain_exactly(friend, guest, blocker)
    end

    it "leaves out someone the author blocked everywhere, from another community" do
      community = lakeside
      author = member_in(community)
      unwelcome = member_in(community)
      elsewhere = lakeside
      [ author, unwelcome ].each { |person| create(:membership, workspace: elsewhere, user: person) }
      Block.create!(workspace: elsewhere, blocker: author, blocked: unwelcome, everywhere: true)

      expect(community.people_to_name(by: author)).not_to include(unwelcome)
    end
  end

  describe "editing what they wrote" do
    it "changes only the author's own resources, never someone else's reflection on it" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author, visibility: "community")
      reflection = memory.add_reflection(by: member_in(community), body: "Mine, not theirs.")

      expect {
        memory.update(own_resources_attributes: [ { id: reflection.id, body: "Rewritten by the author." } ])
      }.to raise_error(ActiveRecord::RecordNotFound)
      expect(reflection.reload.body).to eq("Mine, not theirs.")
    end

    it "adds a photo, credited to the author, cleaned like any upload" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author)

      memory.update!(own_resources_attributes: [
        { kind: "photo", alt_text: "The pier", photo: Rack::Test::UploadedFile.new(StringIO.new(jpeg_with_location), "image/jpeg", true, original_filename: "pier.jpg") }
      ])

      photo = memory.own_parts.find(&:kind_photo?)
      expect(photo.contributor).to eq(author)
      expect(photo).to be_ready_to_serve
      expect(embedded_location?(photo.photo.download)).to be(false)
    end

    it "never removes someone else's reflection on it" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author, visibility: "community")
      reflection = memory.add_reflection(by: member_in(community), body: "Mine, not theirs.")

      expect { memory.update(own_resources_attributes: [ { id: reflection.id, _destroy: "1" } ]) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(MemoryResource.exists?(reflection.id)).to be(true)
    end

    it "removes one of two parts" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author)
      photo = photo_on(memory, by: author)

      memory.update!(own_resources_attributes: [ { id: photo.id, _destroy: "1" } ])

      expect(memory.reload.own_parts.map(&:kind)).to eq([ "written_reflection" ])
    end

    it "adds up to ten photos in one save, and asks for the rest after" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author)
      photo = ->(n) { { kind: "photo", alt_text: "Photo #{n}", photo: Rack::Test::UploadedFile.new(StringIO.new(jpeg_with_location), "image/jpeg", true, original_filename: "p#{n}.jpg") } }

      expect(memory.update(own_resources_attributes: Array.new(11) { |n| photo.(n) })).to be(false)
      expect(memory.errors).to be_added(:base, :too_many_photos, count: 10)
      expect(memory.reload.update(own_resources_attributes: Array.new(10) { |n| photo.(n) })).to be(true)
      expect(memory.reload.own_parts.count(&:kind_photo?)).to eq(10)
    end

    it "keeps at least one thing of the author's" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author)

      memory.update(own_resources_attributes: [ { id: memory.own_parts.first.id, _destroy: "1" } ])

      expect(memory.errors).to be_added(:base, :needs_a_resource)
      expect(memory.reload.own_parts.size).to eq(1)
    end

    it "puts one content warning over everything of the author's, and takes it off when cleared" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author, visibility: "community", content_warning: "  Grief ")
      reflection = memory.add_reflection(by: member_in(community), body: "Someone else's.")

      expect(memory.own_parts.map(&:content_warning)).to eq([ "Grief" ])
      expect(Memory.find(memory.id).content_warning).to eq("Grief")
      memory.update!(content_warning: "")

      expect(memory.reload.own_parts.map(&:content_warning)).to eq([ nil ])
      expect(reflection.reload.content_warning).to be_nil
    end

    it "lists the author's own parts, unsaved ones included, in order" do
      community = lakeside
      author = member_in(community)
      memory = post(community, author, visibility: "community")
      memory.add_reflection(by: member_in(community), body: "Someone else's.")
      memory.own_resources.build(kind: "written_reflection", body: "A second thought.")

      expect(memory.own_parts.map(&:body)).to eq([ "Words.", "A second thought." ])
    end
  end

  describe "while moderation holds it" do
    it "is held when one of the author's own parts is hidden, and not for a hidden reflection by someone else" do
      community = lakeside
      author = member_in(community)
      admin = member_in(community, :admin)
      memory = post(community, author, visibility: "community")
      reflection = memory.add_reflection(by: member_in(community), body: "Someone else's.")

      Flag.hide_directly!(reflection, by: admin, reason: "harassment")
      expect(memory.reload).not_to be_held_by_moderation
      Flag.hide_directly!(memory.own_parts.first, by: admin, reason: "harassment")

      expect(memory.reload).to be_held_by_moderation
    end
  end
end
