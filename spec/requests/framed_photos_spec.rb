require "rails_helper"

RSpec.describe "Photos sent as they are framed", :photos, type: :request, community_members: true, taking_part: true do
  # Its left half is white and its right half black, so a cut shows which part it is.
  def two_halves(width: 2400, height: 1200)
    Vips::Image.black(width / 2, height, bands: 3).invert.join(Vips::Image.black(width / 2, height, bands: 3), :horizontal).cast(:uchar).jpegsave_buffer
  end

  def sent(path)
    get path
    Vips::Image.new_from_buffer(response.body, "")
  end

  def framed_photo(community, framing, by:, **attrs)
    memory = create(:memory, workspace: community, author: by, visibility: "community")
    photo_on(memory, by: by, bytes: two_halves, **attrs).tap { |photo| photo.update_columns(framing: framing) }
  end

  it "sends only the part its author kept, large and small, and never the rest" do
    community = create(:workspace, max_members: 20)
    photo = framed_photo(community, "0 5000 0 5000 10000", by: member_in(community))
    sign_in(member_in(community))

    large, small = [ sent(memory_photo_path(photo)), sent(memory_photo_path(photo, size: "small")) ]

    expect([ large.size, small.size ]).to eq([ [ 1200, 1200 ], [ 1200, 1200 ] ])
    expect([ large.max, small.max ]).to all(be < 20)
    expect(response.headers.to_h).to include("cache-control" => "private, no-store", "content-type" => "image/jpeg")
    expect(embedded_location?(response.body)).to be(false)
  end

  it "turns a photo" do
    community = create(:workspace, max_members: 20)
    photo = framed_photo(community, "90 0 0 10000 10000", by: member_in(community))
    sign_in(member_in(community))

    turned = sent(memory_photo_path(photo))

    expect(turned.size).to eq([ 1200, 2400 ])
    expect(turned.crop(0, 0, 1200, 1000).avg).to be > 200
    expect(sent(memory_photo_path(photo, size: "small")).size).to eq([ 600, 1200 ])
  end

  it "sends nothing, rather than the whole photo, when the part can't be made" do
    community = create(:workspace, max_members: 20)
    photo = framed_photo(community, "0 5000 0 5000 10000", by: member_in(community))
    sign_in(member_in(community))
    allow(ActiveStorage.variant_transformer).to receive(:new).and_raise(Vips::Error, "no")

    [ nil, "small" ].each do |size|
      get memory_photo_path(photo, size: size)

      expect(response).to have_http_status(:not_found)
    end
  end

  it "measures a photo nothing has measured yet" do
    community = create(:workspace, max_members: 20)
    photo = framed_photo(community, "0 5000 0 5000 10000", by: member_in(community))
    photo.image.blob.update!(metadata: {})
    sign_in(member_in(community))

    expect(sent(memory_photo_path(photo)).size).to eq([ 1200, 1200 ])
  end

  it "shows whoever reviews a photo what its community was shown" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    photo = framed_photo(community, "0 5000 0 5000 10000", by: author)
    flag_on(photo, by: person_in(community, "Ben", "Okafor"))
    sign_in(person_in(community, "Pat", "Lind", :admin))

    expect(sent(workspace_moderation_photo_path(community, photo)).size).to eq([ 1200, 1200 ])
  end
end
