require "rails_helper"

RSpec.describe MemoryResource, "written words as rich text", type: :model, community_members: true, taking_part: true do
  def write(html, memory:)
    memory.own_parts.first.tap { |part| part.words = html }
  end

  it "keeps the toolbar's formatting, encrypted at rest, and reads as plain text wherever words are excerpted" do
    community = lakeside
    author = member_in(community)

    part = write("<p>The <strong>regatta</strong>, in <em>rain</em>.</p><ul><li>Oars</li></ul><blockquote>Row!</blockquote>", memory: community_memory(community, author))
    part.save!

    stored = ActionText::EncryptedRichText.find_by!(record: part, name: "words")
    raw = ActiveRecord::Base.connection.select_value("SELECT body FROM action_text_rich_texts WHERE id = #{stored.id}")
    expect(raw).not_to include("regatta")
    expect(JSON.parse(raw)).to include("p" => a_string_matching(%r{\A[A-Za-z0-9+/=]+\z}), "h" => hash_including("iv", "at"))
    expect(part.reload.words.body.to_html).to include("<strong>regatta</strong>", "<em>rain</em>", "<li>Oars</li>", "<blockquote>Row!</blockquote>")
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

  it "keeps only the toolbar's tags, and links that are web or mail, never leaking where the reader came from" do
    community = lakeside
    author = member_in(community)

    part = write(%(<h1>Big</h1><p style="color:red" class="x" onclick="x()">Hi <u>there</u> <b>bold</b> <i>it</i></p>) +
                 %(<a href="https://example.org/a" target="_blank">site</a> <a href="javascript:alert(1)">bad</a> <a href="mailto:a@b.c">mail</a>) +
                 %(<script>alert(1)</script><table><tr><td>cell</td></tr></table>), memory: community_memory(community, author))
    part.save!

    html = part.reload.words.body.to_html
    expect(html).not_to match(/<h1|<u>|<script|<table|style=|class=|onclick|target=|javascript:/)
    expect(html).to include("Big", "there", "<strong>bold</strong>", "<em>it</em>", "cell")
    links = Nokogiri::HTML.fragment(html).css("a")
    expect(links.map { |link| link["href"] }).to eq([ "https://example.org/a", "mailto:a@b.c" ])
    expect(links.map { |link| link["rel"].split.sort }).to all(eq(%w[nofollow noopener noreferrer ugc]))
  end

  it "refuses any attachment, image or embed in the words, in plain words, and keeps nothing" do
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

  # [what a hand-built request sends, the words kept]

  it "keeps the words of every hostile vector and nothing that could run, or refuses it" do
    community = lakeside
    author = member_in(community)
    hostile_vectors = [
    [ %(<a href="data:text/html,<script>x()</script>">a</a>), %(<p>a</p>) ],
    [ %(<a href="vbscript:msgbox(1)">a</a>), %(<p>a</p>) ],
    [ %(<a href="JaVaScRiPt:x()">a</a>), %(<p>a</p>) ],
    [ %(<a href="&#106;avascript:x()">a</a>), %(<p>a</p>) ],
    [ %(<a href="java\tscript:x()">a</a>), %(<p>a</p>) ],
    [ %(<a href="java\nscript:x()">a</a>), %(<p>a</p>) ],
    [ %(<a href="http://[broken">a</a>), %(<p>a</p>) ],
    [ %(<a href="  HTTPS://Club.example/  ">a</a>), %(<p><a href="HTTPS://Club.example/" rel="nofollow noopener noreferrer ugc">a</a></p>) ],
    [ %(<svg><a href="javascript:x()"><text>a</text></a></svg>), :refused ],
    [ %(<math><mi xlink:href="javascript:x()">a</mi></math>), %(<p>a</p>) ],
    [ %(<p><strong><em><a href="https://club.example/" onmouseover="x()">deep</a></em></strong></p>),
    %(<p><strong><em><a href="https://club.example/" rel="nofollow noopener noreferrer ugc">deep</a></em></strong></p>) ],
    [ %(<p>open <strong>never closed <em>either), %(<p>open <strong>never closed <em>either</em></strong></p>) ],
    [ %(<action-text-attachment content="&lt;img src=x onerror=x()&gt;"></action-text-attachment>), :refused ],
    [ %(<p>before<!-- <img src=x onerror=x()> -->after</p>), %(<p>beforeafter</p>) ],
    [ %(<p>a<!--[if IE]><script>x()</script><![endif]-->b</p>), %(<p>ab</p>) ]
    ]

    hostile_vectors.each do |vector, kept|
      part = write("<p>#{vector}</p>".sub("<p><p>", "<p>").sub("</p></p>", "</p>"), memory: community_memory(community, author))

      if kept == :refused
        expect(part.save).to be(false), vector
        expect(part.errors).to be_added(:words, :attachment)
      else
        expect(part.save).to be(true), vector
        expect(part.reload.words.body.to_html).to eq(kept), vector
      end
    end
  end

  it "refuses exactly the set it names: attachments, images and anything embedded" do
    community = lakeside
    author = member_in(community)

    refused = %w[action-text-attachment img picture figure video audio iframe object embed svg]

    refused.each do |tag|
      part = write("<p>Words.</p><#{tag}></#{tag}>", memory: community_memory(community, author))
      expect(part.save).to be(false), tag
    end
    expect(MemoryResource::Words::REFUSED.split(", ")).to match_array(refused)
  end

  it "scrubs words again when they are shown, whatever reached the stored row" do
    community = lakeside
    author = member_in(community)

    part = write("<p>Safe.</p>", memory: community_memory(community, author)).tap(&:save!)
    hostile = %(<p>Safe.<script>x()</script><img src=x onerror=x()><a href="javascript:x()" onclick="x()">a</a>) +
      %(<a href="https://club.example/">b</a><!-- note --></p>)
    part.rich_text_words.update_column(:body, hostile)

    shown = part.reload.words_html
    expect(shown).to eq(%(<p>Safe.a<a href="https://club.example/" rel="nofollow noopener noreferrer ugc">b</a></p>))
    expect(shown).to be_html_safe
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
