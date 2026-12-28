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
end
