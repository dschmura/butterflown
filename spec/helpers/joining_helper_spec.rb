require "rails_helper"

RSpec.describe JoiningHelper do
  it "keeps paragraphs and line breaks, and shows any markup as the words typed" do
    html = Nokogiri::HTML.fragment(helper.plain_paragraphs(%(Pull up a chair.\n\n<a href="https://example.com">Our site</a>\n<img src="x" onerror="alert(1)">)))

    expect(html.css("p").size).to eq(2)
    expect(html.css("a, img, [onerror]")).to be_empty
    expect(html.css("p").last.text).to include(%(<a href="https://example.com">Our site</a>), "<img")
    expect(html.css("p").last.css("br").size).to eq(1)
  end
end
