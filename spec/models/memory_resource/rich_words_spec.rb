require "rails_helper"

RSpec.describe MemoryResource, "written words as rich text", type: :model, community_members: true, taking_part: true do
  def write(html, memory:)
    memory.own_parts.first.tap { |part| part.words = html }
  end

  it "keeps the editor's formatting, encrypted at rest, and reads as plain text wherever words are excerpted" do
    community = lakeside
    author = member_in(community)

    part = write("<p>The <strong>regatta</strong>, in <em>rain</em>.</p><ul><li>Oars</li></ul><blockquote>Row!</blockquote>" \
                 "<p><s>Sank</s> <u>Floated</u> <mark>Won</mark></p>", memory: community_memory(community, author))
    part.save!

    stored = ActionText::EncryptedRichText.find_by!(record: part, name: "words")
    raw = ActiveRecord::Base.connection.select_value("SELECT body FROM action_text_rich_texts WHERE id = #{stored.id}")
    expect(raw).not_to include("regatta")
    expect(JSON.parse(raw)).to include("p" => a_string_matching(%r{\A[A-Za-z0-9+/=]+\z}), "h" => hash_including("iv", "at"))
    expect(part.reload.words.body.to_html).to include("<strong>regatta</strong>", "<em>rain</em>", "<li>Oars</li>", "<blockquote>Row!</blockquote>",
                                                         "<s>Sank</s>", "<u>Floated</u>", "<mark>Won</mark>")
    expect(part.body).to eq(part.words.to_plain_text)
    expect(part.body).to include("The regatta, in rain.")
  end

  it "takes plain text given as body, as seeds and older callers do, into the rich text" do
    community = lakeside
    author = member_in(community)

    memory = community_memory(community, author, body: "Plain <words> & all.")

    part = memory.own_parts.first.reload
    expect(part.read_attribute(:body)).to be_nil
    expect(part.body).to eq("Plain <words> & all.")
    expect(part.words.body.to_html).to include("Plain &lt;words&gt; &amp; all.")
  end

  it "shows the words through Action Text's own sanitizer: the editor's formats, and nothing that could run" do
    community = lakeside
    author = member_in(community)

    part = write(%(<p style="color:red" onclick="x()">Hi <s>struck</s> <u>under</u> <mark>lit</mark> <b>bold</b></p>) +
                 %(<a href="https://example.org/a">site</a> <a href="javascript:alert(1)">bad</a> <a href="mailto:a@b.c">mail</a>) +
                 %(<script>alert(1)</script>), memory: community_memory(community, author))
    part.save!

    shown = Nokogiri::HTML5.fragment(part.reload.words.to_s)
    expect(shown.css("s, u, mark, b").map(&:text)).to eq(%w[struck under lit bold])
    expect(shown.css("script")).to be_empty
    expect(shown.css("[onclick]")).to be_empty
    expect(shown.css("a").filter_map { |link| link["href"] }).to eq([ "https://example.org/a", "mailto:a@b.c" ])
  end

  it "refuses a file the community's upload route didn't make, an image or an embed, in plain words, and keeps nothing" do
    community = lakeside
    author = member_in(community)

    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.png", content_type: "image/png")
    [ %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>),
      %(<p><img src="https://tracker.example/pixel.gif"></p>),
      %(<figure><img src="data:image/png;base64,AAAA"></figure>),
      %(<iframe src="https://example.org"></iframe>) ].each do |payload|
      part = write("<p>Words.</p>#{payload}", memory: community_memory(community, author))

      expect(part.save).to be(false)
      expect(part.errors).to be_added(:words, :attachment)
      expect(MemoryResource.find(part.id).words.body.to_html).to eq("<p>The regatta.</p>")
    end
  end

  it "needs words on a written part, whatever markup is left around them" do
    community = lakeside
    author = member_in(community)

    part = write("<p> </p><p><br></p>", memory: community_memory(community, author))

    expect(part.save).to be(false)
    expect(part.errors).to be_added(:words, :blank)
  end

  it "shows nothing that could run from any hostile vector" do
    community = lakeside
    author = member_in(community)
    hostile_vectors = [
      %(<a href="data:text/html,<script>x()</script>">a</a>),
      %(<a href="vbscript:msgbox(1)">a</a>),
      %(<a href="JaVaScRiPt:x()">a</a>),
      %(<a href="&#106;avascript:x()">a</a>),
      %(<a href="java\tscript:x()">a</a>),
      %(<a href="java\nscript:x()">a</a>),
      %(<math><mi xlink:href="javascript:x()">a</mi></math>),
      %(<p><strong><em><a href="https://club.example/" onmouseover="x()">a</a></em></strong></p>),
      %(<p>a<!--[if IE]><script>x()</script><![endif]--></p>)
    ]

    hostile_vectors.each do |vector|
      part = write("<p>#{vector}</p>", memory: community_memory(community, author))
      part.save!

      shown = Nokogiri::HTML5.fragment(part.reload.words.to_s)
      expect(shown.css("script")).to be_empty, vector
      expect(shown.xpath(".//@*[starts-with(name(), 'on')]")).to be_empty, vector
      expect(shown.xpath(".//@href | .//@xlink:href", "xlink" => "http://www.w3.org/1999/xlink").map(&:value).grep(/script:|data:/i)).to be_empty, vector
    end
  end

  it "refuses exactly the set it names: images and anything embedded written straight into the words" do
    community = lakeside
    author = member_in(community)

    refused = %w[img picture figure video audio iframe object embed svg]

    refused.each do |tag|
      part = write("<p>Words.</p><#{tag}></#{tag}>", memory: community_memory(community, author))
      expect(part.save).to be(false), tag
    end
    expect(MemoryResource::Words::REFUSED.split(", ")).to match_array(refused)
  end

  it "never lets a plain body replace words, or hide their refusal" do
    community = lakeside
    author = member_in(community)

    part = write(%(<p>Words.</p><img src="https://tracker.example/x.gif">), memory: community_memory(community, author))
    part.body = "Plain words instead."

    expect(part.save).to be(false)
    expect(part.errors).to be_added(:words, :attachment)
    saved = community_memory(community, author).own_parts.first
    saved.body = "Swapped in."
    saved.save!
    expect(saved.reload.words.to_plain_text).to eq("The regatta.")
    expect(saved.read_attribute(:body)).to be_nil
  end

  it "leaves a photo's caption as plain text in body" do
    community = lakeside
    author = member_in(community)

    memory = community_memory(community, author)
    photo = MemoryResource.new(memory: memory, contributor: author, kind: "photo", body: "<b>Caption</b>")

    expect(photo.body).to eq("<b>Caption</b>")
    expect(photo.words).to be_blank
  end
end
