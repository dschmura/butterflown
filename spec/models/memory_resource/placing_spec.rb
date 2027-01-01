require "rails_helper"

RSpec.describe MemoryResource, "words that place a photo or a file", :photos, type: :model, community_members: true, taking_part: true, word_files: true do
  def marker(part, **attributes)
    ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: part.attachable_sgid, "content-type": WrittenWords::MARKER, **attributes)
  end

  def write(memory, by:, words:)
    memory.resources.kind_written_reflection.find_by!(contributor: by).tap { |part| part.update!(words: words) }.reload
  end

  it "names them in the order they are written, and says nothing of them as text or as files in the words" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)
    photo = photo_on(memory, by: ana)
    file = memory.resources.create!(contributor: ana, **file_part(uploaded_into(community, by: ana)))

    part = write(memory, by: ana, words: "<p>One.</p>#{marker(file)}<p>Two.</p>#{marker(photo)}")

    expect(part.placed_ids).to eq([ file.id, photo.id ])
    expect(part.word_file_kinds).to be_empty
    expect(part.body.squish).to eq("One. Two.")
  end

  it "keeps each once, without what the editor drew" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)
    photo = photo_on(memory, by: ana)

    part = write(memory, by: ana, words: "<p>One.</p>#{marker(photo, content: "<b>drawn</b>")}#{marker(photo)}")

    expect(part.placed_ids).to eq([ photo.id ])
    expect(part.words.body.to_html).not_to include("drawn")
  end

  it "sets one put inside a paragraph between that paragraph's two halves" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)
    one, two = photo_on(memory, by: ana), photo_on(memory, by: ana)

    part = write(memory, by: ana, words: "<p>One.#{marker(one)}<strong>Two.</strong> Three.#{marker(two)}</p><ul><li>Four.</li></ul>")

    expect(Nokogiri::HTML5.fragment(part.words.body.to_html).children.map { |node| node.text.presence || node["sgid"] })
      .to eq([ "One.", one.attachable_sgid, "Two. Three.", two.attachable_sgid, "Four." ])
    expect(part.body.squish).to eq("One. Two. Three. • Four.")
  end

  it "holds words that only place a photo" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)

    part = write(memory, by: ana, words: marker(photo_on(memory, by: ana)))

    expect(part.placed_ids.size).to eq(1)
  end

  it "drops, without refusing the words, what is someone else's, from another memory, or gone" do
    community = lakeside
    ana, ben = member_in(community), member_in(community)
    memory, another = community_memory(community, ana), community_memory(community, ana)
    gone = photo_on(memory, by: ana)
    others = [ photo_on(memory, by: ben), photo_on(another, by: ana), gone, memory.resources.kind_written_reflection.sole ]
    written = "<p>One.</p>#{others.map { |part| marker(part) }.join}"
    gone.destroy!

    part = write(memory, by: ana, words: written)

    expect(part.words.body.to_html).to eq("<p>One.</p>")
  end

  it "is dropped from a comment" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)
    comment = Comment.new(memory: memory, commentable: memory, author: ana)

    comment.words = "<p>One.</p>#{marker(photo_on(memory, by: ana))}"

    expect(comment.words.body.to_html).to eq("<p>One.</p>")
  end

  it "shows nothing where the words are drawn whole" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)

    part = write(memory, by: ana, words: "<p>One.</p>#{marker(photo_on(memory, by: ana, alt_text: "The dock at dusk"))}")

    expect(part.words.to_s).to include("One.")
    expect(part.words.to_s).not_to match(/dusk|img/)
  end

  it "never lets a file's part hold a marker in place of its file" do
    community = lakeside
    ana = member_in(community)
    memory = community_memory(community, ana)
    photo = photo_on(memory, by: ana)
    file = memory.resources.create!(contributor: ana, **file_part(uploaded_into(community, by: ana)))

    file.words = marker(photo)

    expect(file).not_to be_valid
    expect(file.errors).to be_added(:words, :blank)
  end
end
