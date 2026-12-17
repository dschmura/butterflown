require "rails_helper"

RSpec.describe Embed::Provider do
  def keys_in(*addresses) = addresses.map { described_class.media_in(it)&.key }

  it "finds a YouTube video however its address is written, and keeps only its key" do
    written = %w[
      https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s&list=PLx https://youtu.be/dQw4w9WgXcQ?si=tracking https://m.youtube.com/watch?v=dQw4w9WgXcQ
      https://youtube.com/shorts/dQw4w9WgXcQ https://www.youtube.com/live/dQw4w9WgXcQ/ https://www.youtube.com/embed/dQw4w9WgXcQ https://WWW.YouTube.com/watch?v=dQw4w9WgXcQ
    ]

    expect(keys_in(*written).uniq).to eq([ "dQw4w9WgXcQ" ])
  end

  it "builds each provider's own page, private player and oEmbed addresses" do
    built = %w[https://youtu.be/dQw4w9WgXcQ https://vimeo.com/76979871 https://vimeo.com/76979871/abcdef1234 https://soundcloud.com/an-artist/a-track?in=x].map { described_class.media_in(it) }

    expect(built.map(&:page_url)).to eq(%w[https://www.youtube.com/watch?v=dQw4w9WgXcQ https://vimeo.com/76979871 https://vimeo.com/76979871/abcdef1234 https://soundcloud.com/an-artist/a-track])
    expect(built.map(&:player_url)).to eq(%w[
      https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ https://player.vimeo.com/video/76979871?dnt=1 https://player.vimeo.com/video/76979871?dnt=1&h=abcdef1234
      https://w.soundcloud.com/player/?auto_play=false&url=https%3A%2F%2Fsoundcloud.com%2Fan-artist%2Fa-track
    ])
    expect(built.first.oembed_url).to eq("https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ")
  end

  it "takes no address that only looks like a provider's" do
    dressed_up = %w[
      https://youtube.com.evil.test/watch?v=dQw4w9WgXcQ https://youtube.com@evil.test/watch?v=dQw4w9WgXcQ https://user@youtube.com/watch?v=dQw4w9WgXcQ
      https://youtube.com:8443/watch?v=dQw4w9WgXcQ http://youtube.com/watch?v=dQw4w9WgXcQ https://youtube.com./watch?v=dQw4w9WgXcQ
      https://evil.test/https://youtu.be/dQw4w9WgXcQ javascript://youtube.com/watch?v=dQw4w9WgXcQ //youtube.com/watch?v=dQw4w9WgXcQ
    ]

    expect(keys_in(*dressed_up)).to all(be_nil)
  end

  it "takes no page of a provider's that names no single video or track" do
    pages = [ "https://www.youtube.com/", "https://www.youtube.com/watch", "https://www.youtube.com/watch?v=short", "https://www.youtube.com/watch?v[]=dQw4w9WgXcQ", "https://www.youtube.com/watch?v=dQw4w9WgXcQ\"onload=", "https://www.youtube.com/watch?v=%FF",
              "https://vimeo.com/about", "https://vimeo.com/76979871/../x", "https://soundcloud.com/an-artist", "https://soundcloud.com/a/b/c", "", nil, "not an address" ]

    expect(keys_in(*pages)).to all(be_nil)
  end
end
