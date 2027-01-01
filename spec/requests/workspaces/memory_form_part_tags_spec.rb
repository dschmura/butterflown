require "rails_helper"

# Tags on a photo or a file, sent with the form that holds it. /docs/developer/tags
RSpec.describe "Tags on a photo or file from a memory's form", :photos, :word_files, type: :request, community_members: true, taking_part: true do
  def send_tags(memory, part, words, shown: part.tag_words, **memory_attributes)
    sent = { id: part.id, tag_words: words, tag_words_shown: shown }
    patch workspace_memory_path(memory.workspace, memory), params: { memory: { **memory_attributes, own_resources_attributes: { "0" => sent } } }
  end

  def words_on(part) = part.reload.tags.map(&:name)

  it "tags each as the memory is first saved" do
    community = lakeside
    author = member_in(community)
    photo = { kind: "photo", photo: fixture_file_upload("avatar.png", "image/png"), alt_text: "The pier", tag_words: "Pier, regatta", tag_words_shown: "" }
    file = { **file_part(uploaded_into(community, by: author)), tag_words: "Letters" }
    sign_in(author)

    post workspace_memories_path(community), params: { memory: { visibility: "community", own_resources_attributes: { "0" => photo, "1" => file } } }

    saved = Memory.sole.resources.index_by(&:kind)
    expect(words_on(saved["photo"])).to contain_exactly("Pier", "regatta")
    expect(words_on(saved["file"])).to eq([ "Letters" ])
    expect(saved["photo"].taggings.map(&:added_by).uniq).to eq([ author ])
  end

  it "adds and takes off only what was changed, whoever tagged it meanwhile" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    photo = photo_described(memory, "The pier")
    %w[pier summer].each { |name| photo.tag_with(name, by: author) }
    shown = photo.tag_words
    photo.tag_with("rowing", by: member_in(community))
    photo.taggings.find_by(tag: Tag.for("pier", community: community)).destroy!
    sign_in(author)

    send_tags(memory, photo, "Pier, regatta, Rowing", shown: shown)

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(words_on(photo)).to contain_exactly("rowing", "regatta")
  end

  it "refuses a word too long, or more than one thing holds, and keeps what was there" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    photo = photo_described(memory, "The pier")
    photo.tag_with("pier", by: author)
    sign_in(author)

    { "a" * 61 => [ :too_long, 60 ], (1..21).to_a.join(",") => [ :too_many, 20 ] }.each do |words, (reason, count)|
      send_tags(memory, photo, words)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(ERB::Util.h(I18n.t("activerecord.errors.models.memory_resource.attributes.tag_words.#{reason}", count: count)))
    end
    expect(words_on(photo)).to eq([ "pier" ])
  end

  it "asks for the photo when only its tags came, and keeps them in sight" do
    community = lakeside
    sign_in(member_in(community))
    words = { kind: "written_reflection", words: "<p>Flat calm.</p>" }

    post workspace_memories_path(community), params: { memory: { own_resources_attributes: { "0" => words, "1" => { kind: "photo", tag_words: "Pier", tag_words_shown: "" } } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.css("details[open] input[name$='[tag_words]']").map { |line| line["value"] }).to eq([ "Pier" ])
  end

  it "counts the tags a replaced photo hands on towards what the new one holds" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    old = photo_described(memory, "The pier")
    (1..20).each { |name| old.tag_with(name.to_s, by: author) }
    shown = old.tag_words
    replacing = ->(line) do
      added = { kind: "photo", photo: fixture_file_upload("avatar.png", "image/png"), alt_text: "The pier", replaces_id: old.id, tag_words: line, tag_words_shown: shown }
      { own_resources_attributes: { "0" => { id: old.id, _destroy: "1" }, "1" => added } }
    end
    sign_in(author)

    too_many = Memory.find(memory.id).tap { |found| found.assign_attributes(replacing.call("#{shown}, regatta")) }.own_resources.target.find(&:new_record?)
    expect(too_many.tap(&:valid?).errors.of_kind?(:tag_words, :too_many)).to be(true)
    patch workspace_memory_path(community, memory), params: { memory: replacing.call("#{shown.delete_prefix("1, ")}, regatta") }

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(words_on(memory.resources.reload.kind_photo.sole)).to match_array([ *("2".."20"), "regatta" ])
  end

  it "takes none from an author whose membership may no longer tag" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    photo = photo_described(memory, "The pier")
    community.memberships.find_by!(user: author).update!(preset: "reader")
    sign_in(author)

    send_tags(memory, photo, "regatta", title: "The pond")

    expect(memory.reload.title).to eq("The pond")
    expect(words_on(photo)).to eq([])
  end

  it "leaves a tag with a comma in it out of the line, and on the photo" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    photo = photo_described(memory, "The pier")
    [ "Salem, Oregon", "pier" ].each { |name| photo.tag_with(name, by: author) }
    sign_in(author)

    expect(photo.tag_words).to eq("pier")
    send_tags(memory, photo, "")

    expect(words_on(photo)).to eq([ "Salem, Oregon" ])
  end
end
