# frozen_string_literal: true

require "rails_helper"

# What a reader's page keeps of a video; see /docs/developer/stored-files.
RSpec.describe "A video in a document", type: :request do
  include StoredFileFixtures

  def sanitized(html) = Nokogiri::HTML5.fragment(ApplicationController.helpers.sanitize_action_text_content(ActionText::Content.new(html)))

  it "keeps a player's poster, playsinline and preload none through the readers' sanitizer" do
    html = %(<video controls preload="auto" poster="/files/p" playsinline src="/files/v" title="Video, 0:02"></video>)

    player = sanitized(html).at_css("video")

    expect(player.attributes.transform_values(&:value)).to eq("controls" => "", "preload" => "none", "poster" => "/files/p", "playsinline" => "",
                                                              "src" => "/files/v", "title" => "Video, 0:02")
  end

  it "keeps a caption track inside a player, with its kind, language and label" do
    html = %(<video controls preload="none"><track kind="captions" src="/files/c" srclang="en" label="English"></video>)

    track = sanitized(html).at_css("video > track")

    expect(track&.attributes&.transform_values(&:value)).to eq("kind" => "captions", "src" => "/files/c", "srclang" => "en", "label" => "English")
  end

  it "keeps a poster and a track's src only when each names a stored file's served path" do
    html = %(<video poster="/files/abc?size=1280"><track kind="captions" src="/files/def"></video>) +
           %(<video poster="https://www.gravatar.com/avatar/x"><track kind="captions" src="https://elsewhere.test/c.vtt"></video>) +
           %(<video poster="//files/abc"><track src="/files/def/original"></video>) +
           %(<video poster="/files/abc?size=1280&amp;next=x"><track src="/\\elsewhere.test/c.vtt"></video>) +
           %(<video poster=""><track src=""></video>) +
           %(<video poster="/files/%2E%2E"><track src="/files/%2e%2e/def"></video>)

    kept = sanitized(html).css("video")

    expect(kept.map { [ it["poster"], it.at_css("track")["src"] ] }).to eq([ [ "/files/abc?size=1280", "/files/def" ], [ nil, nil ], [ nil, nil ], [ nil, nil ], [ nil, nil ], [ nil, nil ] ])
  end

  it "drops a track's javascript: or data: src" do
    html = %(<video><track src="javascript:steal()"><track src="data:text/vtt,WEBVTT"></video>)

    tracks = sanitized(html).css("track")

    expect(tracks.map { it["src"] }).to eq([ nil, nil ])
  end

  it "drops what an in-document seek link would need: data attributes, ids and the controller hooks" do
    html = %(<a href="#t=12" id="chapter-1" data-controller="seek" data-action="click->seek#go" data-seek-at-value="12">0:12</a>)

    link = sanitized(html).at_css("a")

    expect(link.attributes.keys).to eq(%w[href])
  end

  it "still strips a script, an event handler and an autoplay from a player and its track" do
    html = %(<video controls autoplay loop onplay="steal()" preload="auto"><track src="/c" onload="steal()"></video><script>steal()</script>)

    kept = sanitized(html).to_html

    expect(kept).not_to match(/script|onplay|onload|autoplay|loop/)
    expect(kept).to include('preload="none"')
  end
end
