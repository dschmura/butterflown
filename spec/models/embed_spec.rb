require "rails_helper"

RSpec.describe Embed do
  include ActiveJob::TestHelper

  it "is made from a provider's address as its key alone, and asks the provider once it is saved" do
    workspace = create(:workspace)
    writer = create(:user)

    embed = described_class.from_address("https://youtu.be/dQw4w9WgXcQ?si=tracking", by: writer, workspace:)

    expect(embed).to have_attributes(provider: "youtube", media_key: "dQw4w9WgXcQ", creator: writer, workspace:, holder: nil, state: "waiting", title: nil)
    expect(Embed::FetchJob).to have_been_enqueued.with(embed)
  end

  it "is not made from any other address" do
    expect { described_class.from_address("https://example.com/watch?v=dQw4w9WgXcQ", by: create(:user), workspace: create(:workspace)) }.not_to change(described_class, :count)
  end

  it "keeps its title encrypted, as one plain line" do
    embed = create(:embed, title: " A\n<b>talk</b> ")

    stored = ActiveRecord::Base.connection.select_value("SELECT title FROM embeds WHERE id = #{embed.id}")
    expect(stored).not_to include("talk")
    expect(embed.reload.title).not_to include("\n")
  end

  it "is its creator's alone until a holder takes it, then whoever its holder shows itself to" do
    project = create(:project)
    document = create(:resource, project:, resourceable: create(:document)).resourceable
    writer, member, outsider = create(:user), project.created_by, create(:user)
    embed = create(:embed, creator: writer, workspace: project.workspace)
    expect([ writer, member, outsider, nil ].map { embed.visible_to?(it) }).to eq([ true, false, false, false ])

    embed.claim!(holder: document)

    expect([ writer, member, outsider, nil ].map { embed.visible_to?(it) }).to eq([ false, true, false, false ])
  end

  it "is taken by one holder only" do
    embed = create(:embed)
    first, second = create_list(:document, 2)

    expect([ embed.claim!(holder: first), embed.claim!(holder: second) ]).to match([ embed, false ])
    expect(embed.reload.holder).to eq(first)
  end

  it "gives its thumbnail to whoever sees it, and its original to nobody" do
    embed = create(:embed)
    thumbnail = embed.replace_thumbnail!(upload: file_fixture("stored_files/gps.jpg").open, uploader: nil)

    expect([ thumbnail.visible_to?(embed.creator), thumbnail.visible_to?(create(:user)), thumbnail.original_for?(embed.creator) ]).to eq([ true, false, false ])
  end

  it "refreshes its holder's page when its thumbnail is ready" do
    document = create(:document)
    thumbnail = create(:embed, holder: document).replace_thumbnail!(upload: file_fixture("stored_files/gps.jpg").open, uploader: nil)

    expect { thumbnail.process(thumbnail.revision) }.to have_broadcasted_to(document.to_gid_param).from_channel(Turbo::StreamsChannel)
  end

  it "asks again at most once a day" do
    create(:embed, checked_at: 2.hours.ago).check_again_if_old
    expect(Embed::FetchJob).not_to have_been_enqueued

    old = create(:embed, checked_at: 2.days.ago)
    old.check_again_if_old

    expect(Embed::FetchJob).to have_been_enqueued.with(old).once
  end

  it "is swept when nobody kept it, and left alone once held" do
    abandoned = create(:embed, created_at: 3.days.ago)
    held = create(:embed, created_at: 3.days.ago, holder: create(:document))
    fresh = create(:embed)

    StoredFilesSweepJob.perform_now

    expect(described_class.all).to contain_exactly(held, fresh)
    expect(described_class.exists?(abandoned.id)).to be(false)
  end
end
