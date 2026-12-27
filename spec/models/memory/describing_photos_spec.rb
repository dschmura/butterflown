require "rails_helper"

# A photo's description is for the people it is shared with, so it can wait until there are any.
RSpec.describe Memory, "photos without a description", :photos, community_members: true, taking_part: true do
  def undescribed(community, author)
    private_memory(community, author).tap { |memory| photo_on(memory, by: author, alt_text: nil) }
  end

  it "keeps one on a memory only its author sees" do
    community = lakeside

    memory = undescribed(community, member_in(community))

    expect(memory.reload.own_parts.last).to have_attributes(kind: "photo", alt_text: nil)
  end

  it "refuses one on a memory posted to anyone else" do
    community = lakeside
    photo = { kind: "photo", photo: Rack::Test::UploadedFile.new(StringIO.new(jpeg_with_location), "image/jpeg", true, original_filename: "pier.jpg") }

    memory = community.post_memory(author: member_in(community), resources: [ photo ], visibility: "community")

    expect(memory).not_to be_persisted
    expect(memory.own_parts.sole.errors).to be_added(:alt_text, :blank)
  end

  it "refuses to share the memory until every photo has one, even when only the audience is sent" do
    community = lakeside
    memory = Memory.find(undescribed(community, member_in(community)).id)

    shared = memory.update(visibility: "community")

    expect(shared).to be(false)
    expect(memory.own_parts.last.errors.details[:alt_text]).to eq([ { error: :blank } ])
    expect(memory.reload.visibility).to eq("only_me")
  end

  it "shares it in the same save that describes the photo, or lets the photo go" do
    community = lakeside
    author = member_in(community)
    described = Memory.find(undescribed(community, author).id)
    emptied = Memory.find(undescribed(community, author).id)

    described.update!(visibility: "community", own_resources_attributes: { "0" => { id: described.own_parts.last.id, alt_text: "The pier" } })
    emptied.update!(visibility: "community", own_resources_attributes: { "0" => { id: emptied.own_parts.last.id, _destroy: "1" } })

    expect(described.reload.own_parts.last.alt_text).to eq("The pier")
    expect(emptied.reload.own_parts.map(&:kind)).to eq([ "written_reflection" ])
  end

  it "lets a description go in the save that makes the memory private again" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    photo = photo_on(memory, by: author)

    memory = Memory.find(memory.id)
    memory.update!(visibility: "only_me", own_resources_attributes: { "0" => { id: photo.id, alt_text: "" } })

    expect(photo.reload.alt_text).to be_blank
  end

  it "still asks for one on someone else's part, whoever sees the memory" do
    community = lakeside
    memory = community_memory(community, member_in(community))

    expect { photo_on(memory, by: member_in(community), alt_text: nil) }.to raise_error(ActiveRecord::RecordInvalid)
  end
end
