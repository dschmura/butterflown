require "rails_helper"

RSpec.describe MemoryResource, "words that are only files", :photos, type: :model, community_members: true, taking_part: true, word_files: true do
  def file_alone(file, type) = %(<action-text-attachment sgid="#{file.attachable_sgid}" content-type="#{type}"></action-text-attachment>)

  it "is kept without a line of text, and knows what kind of files it holds" do
    community = lakeside
    ana = member_in(community)
    dock, pier = Array.new(2) { uploaded_into(community, by: ana) }

    memory = memory_with_words(community, ana, file_alone(dock, "image/jpeg") + file_alone(pier, "image/jpeg"))

    expect(memory.save).to be(true)
    expect(memory.resources.sole.reload).to have_attributes(body: "", word_file_kinds: %w[image image])
  end

  it "still asks for something when there is neither text nor a file" do
    community = lakeside

    memory = memory_with_words(community, member_in(community), "<p><br></p>")

    expect(memory.save).to be(false)
    expect(memory.resources.first.errors).to be_added(:words, :blank)
  end
end
