require "rails_helper"

RSpec.describe Embed::FetchJob do
  include ActiveJob::TestHelper

  def answers(embed, status: 200, **fields) = stub_request(:get, embed.oembed_url).to_return(status:, body: fields.to_json)

  def waiting_embed(**attributes) = create(:embed, state: "waiting", title: nil, checked_at: nil, **attributes)

  def thumbnail_at(address, body: file_fixture("stored_files/gps.jpg").binread, **answer) = stub_request(:get, address).to_return(status: 200, body:, **answer)

  it "keeps the title, and the thumbnail as an image to clean, then refreshes the holder's page" do
    document = create(:document)
    embed = waiting_embed(holder: document)
    answers(embed, title: "A talk", thumbnail_url: "https://i.ytimg.com/vi/x/hqdefault.jpg", html: "<script>evil()</script>")
    thumbnail_at("https://i.ytimg.com/vi/x/hqdefault.jpg")

    expect { described_class.perform_now(embed) }.to have_broadcasted_to(document.to_gid_param).from_channel(Turbo::StreamsChannel)

    expect(embed.reload).to have_attributes(title: "A talk", state: "ready", checked_at: be_present)
    expect(embed.thumbnail_file).to have_attributes(kind: "image", state: "processing", uploader: nil)
  end

  it "asks no host but the provider's image host for a thumbnail, and follows no redirect" do
    %w[http://i.ytimg.com/x.jpg https://169.254.169.254/latest https://i.ytimg.com.evil.test/x.jpg https://i.ytimg.com@evil.test/x.jpg https://i.ytimg.com:8443/x.jpg file:///etc/passwd not\ one].each do |address|
      embed = waiting_embed
      answers(embed, title: "A talk", thumbnail_url: address)

      described_class.perform_now(embed)

      expect(embed.reload).to have_attributes(state: "ready", thumbnail_file: nil)
    end

    embed = waiting_embed
    answers(embed, title: "A talk", thumbnail_url: "https://i.ytimg.com/moved.jpg")
    stub_request(:get, "https://i.ytimg.com/moved.jpg").to_return(status: 302, headers: { "Location" => "http://127.0.0.1/" })
    described_class.perform_now(embed)
    expect(embed.reload).to have_attributes(state: "ready", thumbnail_file: nil)
  end

  it "goes without a thumbnail that is too large or no image" do
    [ "x" * (Embed::Oembed::THUMBNAIL_BYTES + 1), "<html></html>" ].each do |body|
      embed = waiting_embed
      answers(embed, title: "A talk", thumbnail_url: "https://i.ytimg.com/x.jpg")
      thumbnail_at("https://i.ytimg.com/x.jpg", body:)

      described_class.perform_now(embed)

      expect(embed.reload).to have_attributes(state: "ready", thumbnail_file: nil)
    end
  end

  it "goes without a thumbnail its workspace has no room for, keeping the title" do
    embed = waiting_embed
    answers(embed, title: "A talk", thumbnail_url: "https://i.ytimg.com/x.jpg")
    thumbnail_at("https://i.ytimg.com/x.jpg")
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)

    described_class.perform_now(embed)

    expect(embed.reload).to have_attributes(title: "A talk", state: "ready", thumbnail_file: nil)
  end

  it "keeps the title it had when the provider no longer offers it" do
    embed = create(:embed, title: "A talk")
    answers(embed, status: 404)

    described_class.perform_now(embed)

    expect(embed.reload).to have_attributes(state: "unavailable", title: "A talk")
  end

  it "tries again when the provider gives no usable answer, then says it was not read" do
    embed = waiting_embed
    stub_request(:get, embed.oembed_url).to_timeout.then.to_return(status: 503).then.to_return(status: 200, body: "<html>").then.to_return(status: 200, body: "[]").then.to_return(status: 200, body: "x" * 300_000)

    perform_enqueued_jobs { described_class.perform_later(embed) }

    expect(a_request(:get, embed.oembed_url)).to have_been_made.times(5)
    expect(embed.reload.state).to eq("unread")
  end
end
