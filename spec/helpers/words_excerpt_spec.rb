require "rails_helper"

RSpec.describe MemoriesHelper, "#words_excerpt", type: :helper do
  def part(html) = build(:memory_resource, words: nil).tap { |written| written.words.body = html }

  def file(type) = %(<action-text-attachment content-type="#{type}"></action-text-attachment>)

  it "quotes the opening words, and names no file beside them" do
    expect(helper.words_excerpt(part("<p>We rowed home in the rain.</p>#{file('video/mp4')}"), length: 15)).to eq("We rowed...")
  end

  it "says what the files are when there are no words" do
    written = part([ "video/mp4", "audio/mpeg", "audio/mpeg", "application/pdf", "image/png" ].map { file(it) }.join)

    expect(helper.words_excerpt(written, length: 160)).to eq("A video, 2 recordings, A PDF, A picture")
  end

  it "names the first photo placed where nothing is written, if the reader may see it", :photos, community_members: true, taking_part: true do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The dock", community: community, author: author)
    photo = photo_described(memory, "The dock")
    placing = part(%(<action-text-attachment sgid="#{photo.attachable_sgid}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>))

    acting_as(member_in(community)) do
      expect(helper.words_excerpt(placing, length: 160)).to eq("The dock")

      photo.update!(content_warning: "Grief")
      expect(helper.words_excerpt(placing, length: 160)).to eq("")

      photo.update!(content_warning: nil)
      photo.hide!
      expect(helper.words_excerpt(placing, length: 160)).to eq("")
    end
  end
end
