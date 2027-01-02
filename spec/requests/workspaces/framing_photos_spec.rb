require "rails_helper"

# How a photo is turned and cut, sent with the form that holds it. /docs/developer/memories
RSpec.describe "Framing a photo on a memory's form", :photos, type: :request, community_members: true, taking_part: true do
  def frame(photo, framing)
    memory = photo.memory
    patch workspace_memory_path(memory.workspace, memory), params: { memory: { own_resources_attributes: { "0" => { id: photo.id, framing: framing } } } }
  end

  def framed_as(photo, framing) = frame(photo, framing).then { expect(response).to redirect_to(workspace_memory_path(photo.memory.workspace, photo.memory)) }

  def use_again(photo, community:, by:) = photo_on_form(community, by: by, photo_id: photo.photo_id)

  def photo_on_form(community, by:, **sent)
    post workspace_memories_path(community), params: { memory: { visibility: "only_me", own_resources_attributes: { "0" => { kind: "photo", alt_text: "The pier", **sent } } } }
    Memory.where(author: by).order(:id).last.resources.sole
  end

  it "keeps how a photo is framed as the memory is first saved, and when it is changed later" do
    community = lakeside
    author = member_in(community)
    sign_in(author)

    photo = photo_on_form(community, by: author, photo: fixture_file_upload("avatar.png", "image/png"), framing: "90 0 0 10000 10000")
    expect(photo.framing).to eq("90 0 0 10000 10000")
    framed_as(photo, "90 1000 1000 5000 5000")

    expect(photo.reload.framing).to eq("90 1000 1000 5000 5000")
    get edit_workspace_memory_path(community, photo.memory)
    expect(parsed_page.at_css("input[name$='[framing]']")["data-drawn"]).to eq("90 1000 1000 5000 5000")
  end

  it "keeps a later crop when a form opened before it is saved" do
    community = lakeside
    author = member_in(community)
    photo = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    framed_as(photo, "0 0 0 9000 9000")
    get edit_workspace_memory_path(community, photo.memory)
    sent_by_the_older_form = parsed_page.at_css("input[name$='[framing]']")["value"].to_s

    framed_as(photo, "0 5000 0 5000 10000")
    framed_as(photo, sent_by_the_older_form)

    expect(photo.reload.framing).to eq("0 5000 0 5000 10000")
  end

  it "leaves a photo as it was framed when a form says nothing of it, and shows all of it when asked" do
    community = lakeside
    author = member_in(community)
    photo = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    framed_as(photo, "0 0 0 5000 5000")

    framed_as(photo, "")
    expect(photo.reload.framing).to eq("0 0 0 5000 5000")
    framed_as(photo, "0 0 0 10000 10000")

    expect(Photo::Framing.parse(photo.reload.framing)).to be_nil
  end

  it "refuses what is no turn or part of a photo" do
    community = lakeside
    author = member_in(community)
    photo = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)

    frame(photo, "45 0 0 99999 10000")

    expect(response).to have_http_status(:unprocessable_content)
    expect(photo.reload.framing).to be_nil
  end

  it "is each memory's own, and a photo used again starts as it was last framed" do
    community = lakeside
    author = member_in(community)
    first = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    framed_as(first, "0 0 0 5000 5000")

    second = use_again(first, community: community, by: author)
    expect(second.framing).to eq("0 0 0 5000 5000")
    framed_as(second, "0 5000 5000 5000 5000")

    expect([ first, second ].map { |photo| photo.reload.framing }).to eq([ "0 0 0 5000 5000", "0 5000 5000 5000 5000" ])
    expect(use_again(first, community: community, by: author).framing).to eq("0 5000 5000 5000 5000")
  end

  def frame_everywhere(photo, framing)
    memory = photo.memory
    sent = { id: photo.id, framing: framing, framed_everywhere: "1" }
    patch workspace_memory_path(memory.workspace, memory), params: { memory: { own_resources_attributes: { "0" => sent } } }
    expect(response).to redirect_to(workspace_memory_path(memory.workspace, memory))
  end

  def framings(*photos) = photos.map { |photo| photo.reload.framing }

  it "frames a photo the same way in its other memories when asked, changed here or not" do
    community = lakeside
    author = member_in(community)
    first = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    second = use_again(first, community: community, by: author)

    frame_everywhere(first, "0 0 0 5000 5000")
    expect(framings(first, second, first.owned_photo)).to eq([ "0 0 0 5000 5000" ] * 3)

    framed_as(second, "90 0 0 10000 10000")
    frame_everywhere(first, "0 0 0 5000 5000")
    expect(framings(first, second, first.owned_photo)).to eq([ "0 0 0 5000 5000" ] * 3)
  end

  it "leaves its other memories' crops when asked for the same of a photo never framed here" do
    community = lakeside
    author = member_in(community)
    first = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    second = use_again(first, community: community, by: author)
    framed_as(second, "0 5000 0 5000 10000")

    frame_everywhere(first, "")
    expect(framings(first, second)).to eq([ nil, "0 5000 0 5000 10000" ])

    frame_everywhere(first, "0 0 0 10000 10000")
    expect(framings(first, second)).to eq([ "0 0 0 10000 10000" ] * 2)
  end

  it "frames a reflection's photo, and its other memories' when asked" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    memory.add_reflection(by: writer, body: "I was in the pit band that night")
    photo = photo_on(memory, by: writer)
    sign_in(writer)
    other = use_again(photo, community: community, by: writer)

    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: { "0" => { id: photo.id, framing: "0 0 0 5000 5000", framed_everywhere: "1" } } } }

    expect(response).to have_http_status(:redirect)
    expect(framings(photo, other)).to eq([ "0 0 0 5000 5000" ] * 2)
  end

  it "asks each time, and leaves the other memories alone once it isn't asked" do
    community = lakeside
    author = member_in(community)
    first = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    second = use_again(first, community: community, by: author)
    frame_everywhere(first, "0 0 0 5000 5000")

    framed_as(first, "90 0 0 10000 10000")

    expect(framings(first, second)).to eq([ "90 0 0 10000 10000", "0 0 0 5000 5000" ])
  end

  it "keeps the framing of a use its owner can't change now, and never touches another person's photo" do
    community = lakeside
    author = member_in(community)
    first = photo_described(memory_with("The pier", community: community, author: author), "The pier")
    sign_in(author)
    held = use_again(first, community: community, by: author)
    held.update_columns(hidden_at: Time.current)
    elsewhere = photo_described(memory_with("The pier", community: community, author: member_in(community)), "The pier")

    frame_everywhere(first, "0 0 0 5000 5000")

    expect(framings(first, held, elsewhere)).to eq([ "0 0 0 5000 5000", nil, nil ])
  end
end
