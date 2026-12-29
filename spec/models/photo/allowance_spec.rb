require "rails_helper"

RSpec.describe Photo::Allowance, :photos, type: :model, community_members: true, taking_part: true do
  include PhotoHelpers

  def bytes_of(photo) = photo.image.blob.byte_size + photo.image_original.blob.byte_size

  it "is 500 MB a person" do
    allowance = described_class.new(create(:user))

    expect(allowance).to have_attributes(total: 500.megabytes, used: 0, left: 500.megabytes)
  end

  it "counts the original and the copy of each photo in no memory, and nobody else's" do
    community = lakeside
    me, other = Array.new(2) { member_in(community) }
    in_a_memory = photo_on(community_memory(community, me), by: me).owned_photo
    loose, _theirs = [ me, other ].map { |person| photo_on(community_memory(community, person), by: person).tap(&:destroy!).owned_photo }

    expect(described_class.new(me).used).to eq(bytes_of(loose))

    in_a_memory.parts.sole.destroy!
    expect(described_class.new(me)).to have_attributes(used: bytes_of(loose) + bytes_of(in_a_memory), left: 500.megabytes - bytes_of(loose) - bytes_of(in_a_memory))
  end

  it "has none left, never less, once photos off memories pass it" do
    community = lakeside
    me = member_in(community)
    photo_on(community_memory(community, me), by: me).destroy!
    allow(described_class).to receive(:bytes).and_return(10)

    expect(described_class.new(me).left).to eq(0)
  end
end
