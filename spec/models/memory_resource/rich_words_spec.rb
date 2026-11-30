require "rails_helper"

RSpec.describe MemoryResource, "written words as rich text", type: :model, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:author) { member_in(community) }

  def write(html, memory: community_memory(community, author))
    memory.own_parts.first.tap { |part| part.words = html }
  end

  it "keeps the toolbar's formatting, encrypted at rest, and reads as plain text wherever words are excerpted" do
    part = write("<p>The <strong>regatta</strong>, in <em>rain</em>.</p><ul><li>Oars</li></ul><blockquote>Row!</blockquote>")
    part.save!

    stored = ActionText::EncryptedRichText.find_by!(record: part, name: "words")
    expect(stored.read_attribute_before_type_cast(:body)).not_to include("regatta")
    expect(part.reload.words.body.to_html).to include("<strong>regatta</strong>", "<em>rain</em>", "<li>Oars</li>", "<blockquote>Row!</blockquote>")
    expect(part.body).to eq(part.words.to_plain_text)
    expect(part.body).to include("The regatta, in rain.")
  end

  it "takes plain text given as body, as seeds and older callers do, into the rich text" do
    memory = community_memory(community, author, body: "Plain <words> & all.")

    part = memory.own_parts.first.reload
    expect(part.read_attribute(:body)).to be_nil
    expect(part.body).to eq("Plain <words> & all.")
    expect(part.words.body.to_html).to include("Plain &lt;words&gt; &amp; all.")
  end

  it "keeps only the toolbar's tags, and links that are web or mail, never leaking where the reader came from" do
    part = write(%(<h1>Big</h1><p style="color:red" class="x" onclick="x()">Hi <u>there</u> <b>bold</b> <i>it</i></p>) +
                 %(<a href="https://example.org/a" target="_blank">site</a> <a href="javascript:alert(1)">bad</a> <a href="mailto:a@b.c">mail</a>) +
                 %(<script>alert(1)</script><table><tr><td>cell</td></tr></table>))
    part.save!

    html = part.reload.words.body.to_html
    expect(html).not_to match(/<h1|<u>|<script|<table|style=|class=|onclick|target=|javascript:/)
    expect(html).to include("Big", "there", "<strong>bold</strong>", "<em>it</em>", "cell")
    links = Nokogiri::HTML.fragment(html).css("a")
    expect(links.map { |link| link["href"] }).to eq([ "https://example.org/a", "mailto:a@b.c" ])
    expect(links.map { |link| link["rel"].split.sort }).to all(eq(%w[nofollow noopener noreferrer ugc]))
  end

  it "refuses any attachment, image or embed in the words, in plain words, and keeps nothing" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.png", content_type: "image/png")
    [ %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>),
      %(<p><img src="https://tracker.example/pixel.gif"></p>),
      %(<figure><img src="data:image/png;base64,AAAA"></figure>),
      %(<iframe src="https://example.org"></iframe>) ].each do |payload|
      part = write("<p>Words.</p>#{payload}")

      expect(part.save).to be(false)
      expect(part.errors).to be_added(:words, :attachment)
      expect(MemoryResource.find(part.id).words.body.to_html).to eq("<p>The regatta.</p>")
    end
  end

  it "needs words on a written part, whatever markup is left around them" do
    part = write("<p> </p><p><br></p>")

    expect(part.save).to be(false)
    expect(part.errors).to be_added(:words, :blank)
  end

  it "leaves a photo's caption as plain text in body" do
    memory = community_memory(community, author)
    photo = MemoryResource.new(memory: memory, contributor: author, kind: "photo", body: "<b>Caption</b>")

    expect(photo.body).to eq("<b>Caption</b>")
    expect(photo.words).to be_blank
  end
end
