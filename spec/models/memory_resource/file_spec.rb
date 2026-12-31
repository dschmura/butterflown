require "rails_helper"

RSpec.describe MemoryResource, "a file as a part of its own", :photos, type: :model, community_members: true, taking_part: true, word_files: true do
  def memory_with_file(community, author, words, **attrs)
    community.post_memory(author: author, visibility: "community",
      resources: [ { kind: "written_reflection", body: "The dock." }, { kind: "file", words: words, **attrs } ])
  end

  def file_errors(memory)
    memory.save
    memory.own_parts.find { |part| part.kind == "file" }.errors
  end

  it "holds one file its writer uploaded, claimed and prepared as a file in the words is" do
    community = lakeside
    ana = member_in(community)
    letter = uploaded_into(community, by: ana)

    memory = memory_with_file(community, ana, file_node(letter, caption: "The letter home."))

    expect(memory.save).to be(true)
    part = memory.resources.find_by!(kind: "file")
    expect(letter.reload.holder).to eq(part)
    expect(finish_preparing(letter).state).to eq("ready")
    expect(part).to have_attributes(body: nil, word_file_kinds: %w[image])
    expect(part.word_file_descriptions).to eq(letter.id => { alt: nil, caption: "The letter home." })
  end

  it "needs a file" do
    community = lakeside

    errors = file_errors(memory_with_file(community, member_in(community), ""))

    expect(errors).to be_added(:words, :blank)
  end

  it "holds no second file, and no writing beside one or instead of it" do
    community = lakeside
    ana = member_in(community)
    dock, pier = Array.new(2) { uploaded_into(community, by: ana) }

    two = file_errors(memory_with_file(community, ana, file_node(dock) + file_node(pier)))
    written_beside = file_errors(memory_with_file(community, ana, words_with(dock)))
    written_instead = file_errors(memory_with_file(community, ana, "<p>The dock.</p>"))

    expect([ two, written_beside, written_instead ]).to all(be_added(:words, :attachment))
  end

  it "takes nobody else's file" do
    community = lakeside
    theirs = uploaded_into(community, by: member_in(community))

    errors = file_errors(memory_with_file(community, member_in(community), file_node(theirs)))

    expect(errors[:words]).to be_present
    expect(theirs.reload.holder).to be_nil
  end

  it "drops any plain words sent with it, which no page would show" do
    community = lakeside
    ana = member_in(community)

    memory = memory_with_file(community, ana, file_node(uploaded_into(community, by: ana)), body: "Unseen.")
    memory.save!

    part = memory.resources.find_by!(kind: "file")
    expect(part.read_attribute(:body)).to be_nil
    expect(part.word_file_kinds).to eq(%w[image])
  end
end
