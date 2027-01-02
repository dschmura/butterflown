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
  end

  it "sends a cut photo without what its file says of where it was taken" do
    community = create(:workspace, max_members: 20)
    photo = framed_photo(community, "0 5000 0 5000 10000", by: member_in(community))
    photo.image.blob.tap { |blob| blob.upload(StringIO.new(with_location(Vips::Image.black(2400, 1200, bands: 3)).jpegsave_buffer)) }.save!
    sign_in(member_in(community))

    get memory_photo_path(photo)

    expect(embedded_location?(photo.image.download)).to be(true)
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

  it "shows a person their own photo as they last framed it, and all of it where they frame it" do
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    photo = framed_photo(community, nil, by: author)
    photo.update!(framing: "0 5000 0 5000 10000")
    sign_in(author)

    expect(sent(photo_path(photo.photo_id)).size).to eq([ 1200, 1200 ])
    expect(sent(photo_path(photo.photo_id, whole: true)).size).to eq([ 2400, 1200 ])
    get edit_workspace_memory_path(community, photo.memory)
    expect(parsed_page.at_css("[data-photo-framing]").to_h).to include("data-whole" => photo_path(photo.photo_id, size: "small", whole: true), "data-drawn" => "0 5000 0 5000 10000")

    sign_in(member_in(community))
    get photo_path(photo.photo_id, whole: true)
    expect(response).to have_http_status(:not_found)
  end

  it "keeps each photo as it was framed on the memory someone keeps their part of" do
    community = lakeside
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: member_in(community), visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
    photo = photo_on(memory, by: writer, framing: "0 5000 0 5000 10000")
    photo.owned_photo.update!(framing: nil)
    memory.discard!

    kept = reflection.keep_as_memory!(visibility: "only_me")

    expect(kept.resources.find(&:kind_photo?).framing).to eq("0 5000 0 5000 10000")
  end

  it "keeps a photo shown whole that way, though it was cropped in another memory since" do
    community = lakeside
    writer = member_in(community)
    memory = create(:memory, workspace: community, author: member_in(community), visibility: "community")
    reflection = memory.add_reflection(by: writer, body: "I was in the pit band that night")
    photo_on(memory, by: writer).owned_photo.update!(framing: "0 5000 0 5000 10000")
    memory.discard!

    kept = reflection.keep_as_memory!(visibility: "only_me")

    expect(Photo::Framing.parse(kept.resources.find(&:kind_photo?).framing)).to be_nil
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
