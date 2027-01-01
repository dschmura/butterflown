require "rails_helper"

# A person's own photos to use in a memory or a reflection, and the forms that take them. See /docs/developer/screens.
RSpec.describe "Choosing from Your photos", :photos, type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  def as_the_dialog = { "Turbo-Frame" => "photo-choices" }

  def own_photo(community, by:, title: nil, **) = photo_on(community_memory(community, by, title: title), by: by, **).owned_photo

  def boxes = parsed_page.css("input[type=checkbox]")

  def chosen(photo, **fields) = { "1" => { kind: "photo", photo_id: photo.id, **fields } }

  it "offers the person's own photos, with what the form needs of each and where it is used" do
    community = lakeside
    me = member_in(community)
    photo = own_photo(community, by: me, title: "The regatta", alt_text: "Boats at the start", taken_on: "May 1998", place: "The pond")
    own_photo(community, by: member_in(community), alt_text: "Somebody else's")
    sign_in(me)

    get photo_choices_path, headers: as_the_dialog

    expect(boxes.sole.to_h).to include("value" => photo.id.to_s, "data-src" => photo_path(photo, size: "small"), "data-description" => "Boats at the start",
      "data-taken-on" => "May 1998", "data-place" => "The pond")
    expect(boxes.sole.parent.parent.text.squish).to include("Boats at the start", "May 1998 · The pond", I18n.t("photos.choices.used_in", places: "“The regatta”, Lakeside School"))
  end

  it "asks someone signed out to sign in, and leads a visit of its own to Your photos" do
    get photo_choices_path, headers: as_the_dialog
    expect(response).to redirect_to(new_session_path)

    sign_in(member_in(lakeside))
    get photo_choices_path

    expect(response).to redirect_to(photos_path)
  end

  it "offers no choice to someone with no photos yet" do
    community = lakeside
    me = member_in(community)
    sign_in(me)

    get new_workspace_memory_path(community)
    expect(response.body).not_to include(%(id="photo-chooser"))

    own_photo(community, by: me)
    get new_workspace_memory_path(community)
    expect(response.body).to include(%(id="photo-chooser"), I18n.t("workspaces.memories.form.add.own"))
  end

  it "uses a chosen photo in a new memory, and again in one already there" do
    community = lakeside
    me = member_in(community)
    photo = own_photo(community, by: me, alt_text: "Boats at the start")
    other = community_memory(community, me)
    sign_in(me)

    post workspace_memories_path(community), params: { memory: { title: "Race day", visibility: "community", own_resources_attributes: chosen(photo, alt_text: "Eight boats") } }
    patch workspace_memory_path(community, other), params: { memory: { own_resources_attributes: chosen(photo, alt_text: "Eight boats") } }

    expect(photo.parts.reload.map(&:alt_text)).to eq([ "Eight boats" ] * 3)
    expect(photo.parts.map(&:memory)).to include(other)
  end

  it "takes the date off a chosen photo whose date was cleared, and leaves it on one sent without" do
    community = lakeside
    me = member_in(community)
    cleared, kept = Array.new(2) { own_photo(community, by: me, alt_text: "Boats", taken_on: "1998-05", place: "The pond") }
    nothing = { year: "", part: "", day: "", around: "0" }
    sign_in(me)

    post workspace_memories_path(community), params: { memory: { title: "Race day", own_resources_attributes: chosen(cleared, alt_text: "Boats", moment_attributes: nothing) } }
    post workspace_memories_path(community), params: { memory: { title: "Race night", own_resources_attributes: chosen(kept, alt_text: "Boats") } }

    expect([ cleared.reload, *cleared.parts ].map { |photo| photo.taken_on.to_s }).to all(eq(""))
    expect([ kept.reload, *kept.parts ].map(&:taken_on)).to all(eq("1998-05"))
  end

  it "uses a chosen photo in a reflection" do
    community = lakeside
    me = member_in(community)
    photo = own_photo(community, by: me, alt_text: "Boats at the start")
    memory = community_memory(community, member_in(community))
    sign_in(me)

    post workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: {
      "0" => { kind: "written_reflection", words: "I was there too." }, **chosen(photo, alt_text: "Boats at the start") } } }

    expect(photo.parts.reload.map(&:memory)).to include(memory)
  end

  it "keeps a chosen photo when the save is refused, and says when it is used elsewhere" do
    community = lakeside
    me = member_in(community)
    photo = own_photo(community, by: me, alt_text: "Boats at the start")
    sign_in(me)

    post workspace_memories_path(community), params: { memory: { title: "x" * 500, visibility: "community", own_resources_attributes: chosen(photo, alt_text: "Eight boats") } }

    block = parsed_page.at_css("[data-memory-new-photo][data-photo-id='#{photo.id}']")
    expect(response).to have_http_status(:unprocessable_content)
    expect(block.at_css("input[name$='[photo_id]']")["value"]).to eq(photo.id.to_s)
    expect(block.at_css("input[name$='[alt_text]']")["value"]).to eq("Eight boats")
    expect(block.at_css("[data-photo-preview] img")["src"]).to eq(photo_path(photo, size: "small"))
    expect(block.at_css("[data-photo-file]")["hidden"]).to be_present
    expect(block.at_css("[data-photo-shared]")["hidden"]).to be_nil
  end

  it "refuses someone else's photo, showing nothing of it, and asks for another" do
    community = lakeside
    me, other = Array.new(2) { member_in(community) }
    theirs = own_photo(community, by: other, alt_text: "Somebody else's")
    sign_in(me)

    post workspace_memories_path(community), params: { memory: { visibility: "community", own_resources_attributes: chosen(theirs) } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("That photo isn’t in Your photos any more")
    expect(response.body).not_to include("Somebody else", photo_path(theirs))
    expect(parsed_page.at_css("[data-memory-new-photo] [data-photo-file]")["hidden"]).to be_nil
    expect(theirs.parts.count).to eq(1)
  end

  it "never swaps the photo of a part already saved" do
    community = lakeside
    me = member_in(community)
    saved, other = Array.new(2) { own_photo(community, by: me) }
    memory = saved.parts.sole.memory
    upload = Rack::Test::UploadedFile.new(StringIO.new(png_with_location), "image/png", original_filename: "other.png")
    sign_in(me)

    patch workspace_memory_path(community, memory), params: { memory: { own_resources_attributes: {
      "1" => { id: saved.parts.sole.id, photo_id: other.id, photo: upload, alt_text: "Boats" } } } }

    expect(saved.parts.reload.sole).to have_attributes(memory: memory, alt_text: "Boats")
    expect(saved.reload.image.filename.to_s).not_to include("other")
  end

  it "says on a saved photo that its words are shared only while another memory has it" do
    community = lakeside
    me = member_in(community)
    photo = own_photo(community, by: me)
    memory = photo.parts.sole.memory
    note = lambda do
      get(edit_workspace_memory_path(community, memory))
      shared = parsed_page.at_css("[data-memory-photo] [data-photo-shared]")
      described = parsed_page.css("[data-memory-photo] input[type=text]").count { |field| field["aria-describedby"].to_s.split.include?(shared["id"]) }
      [ shared["hidden"].nil?, described ]
    end
    sign_in(me)

    expect(note.call).to eq([ false, 0 ])
    MemoryResource.create!(memory: community_memory(community, me), contributor: me, kind: "photo", photo_id: photo.id)
    expect(note.call).to eq([ true, 3 ])
  end
end
