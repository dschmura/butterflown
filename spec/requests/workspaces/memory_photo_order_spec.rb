require "rails_helper"

RSpec.describe "The order of a memory's photos", :photos, type: :request, community_members: true, taking_part: true do
  def on_the_page = parsed_page.css("[data-photo-grid] button img").map { |image| image["alt"] }

  it "is the one its author gives them, on the page, in the viewer and on the form" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", "The lake", community: community, author: author)
    sign_in(author)

    patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: {
      "0" => { id: photo_described(memory, "The pier").id, position: "3" }, "1" => { id: photo_described(memory, "The dock").id, position: "1" },
      "2" => { id: photo_described(memory, "The lake").id, position: "2" } } } }
    get workspace_memory_path(community, memory)

    expect(on_the_page).to eq([ "The dock", "The lake", "The pier" ])
    expect(parsed_page.css("[data-photo-viewer-target='slide'] img").map { |image| image["alt"] }).to eq([ "The dock", "The lake", "The pier" ])

    get edit_workspace_memory_path(community, memory)

    expect(parsed_page.css("[data-memory-photo] > img").map { |image| image["alt"] }).to eq([ "The dock", "The lake", "The pier" ])
  end

  it "puts one added since after the rest" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", community: community, author: author)
    photo_described(memory, "The pier").update!(position: 2)
    photo_described(memory, "The dock").update!(position: 1)
    photo_on(memory, by: author, alt_text: "The lake")
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    expect(on_the_page).to eq([ "The dock", "The pier", "The lake" ])
  end

  it "numbers those not described yet in that order" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", "The dock", community: community, author: author)
    photo_described(memory, "The pier").update!(position: 2)
    photo_described(memory, "The dock").update!(position: 1)

    ids = photo_described(memory, "The pier").ids_among_its_photos

    expect(ids).to eq([ photo_described(memory, "The dock").id, photo_described(memory, "The pier").id ])
  end
end
