require "rails_helper"

RSpec.describe "The health check at /up, for photo originals", type: :request do
  around do |example|
    HealthController.forget_unreadable_originals!
    example.run
  ensure
    HealthController.forget_unreadable_originals!
  end

  def queries_while
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:sql].start_with?("PRAGMA") }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  it "is up, as Rails' own check is, while every photo original's key is held" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(0)

    get "/up"

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("background-color: green")
  end

  it "is down with a bare 503 while any original's key is gone, telling the log, not the world, how many" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(3)
    allow(Rails.logger).to receive(:error)

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
    expect(response.media_type).to eq("text/plain")
    expect(response.body).to eq("Service unavailable")
    expect(Rails.logger).to have_received(:error).with(a_string_including("no longer has: 3", "Restore the old key")).once
  end

  it "is down for a real original whose key the app no longer holds, end to end" do
    member = create(:membership)
    memory = create(:memory, workspace: member.workspace, author: member.user, visibility: "community")
    photo = MemoryResource.new(memory: memory, contributor: member.user, kind: "photo", alt_text: "x")
    photo.photo.attach(io: StringIO.new(Vips::Image.black(8, 8, bands: 3).jpegsave_buffer), filename: "p.jpg", content_type: "image/jpeg")
    photo.save!
    get "/up"
    expect(response).to have_http_status(:ok)

    HealthController.forget_unreadable_originals!
    photo.owned_photo.update_columns(original_key_fingerprint: "0000000000000000")
    get "/up"

    expect(response).to have_http_status(:service_unavailable)
  end

  it "counts once per process, however often it is asked, and logs a failure once" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(2)
    allow(Rails.logger).to receive(:error)

    3.times { get "/up" }

    expect(MemoryResource::Photo::Original).to have_received(:unreadable_count).once
    expect(Rails.logger).to have_received(:error).once
  end

  # Stored files, people's photos, and photos on a memory with no record of their contributor's yet.
  it "runs one query for each kind of original on the first check, and none after" do
    first = queries_while { get "/up" }
    later = queries_while { get "/up" }

    expect([ first, later ]).to eq([ 3, 0 ])
  end

  it "fails, as for any database problem, when the database can't be read, and asks again next time" do
    calls = 0
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count) do
      calls += 1
      calls == 1 ? raise(ActiveRecord::ConnectionNotEstablished) : 0
    end

    get "/up"
    expect(response).to have_http_status(:internal_server_error)

    get "/up"
    expect(response).to have_http_status(:ok)
  end

  it "is down for a photo original even where stored files are set not to fail it" do
    allow(StoredFiles).to receive(:config).and_return(StoredFiles.config.dup.tap { it.unreadable_originals_fail_health_check = false })
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(1)

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
  end

  it "is down for a stored file too, as this app sets it, and logs both kinds" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(3)
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(2)
    allow(Rails.logger).to receive(:error)

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
    expect(Rails.logger).to have_received(:error).with(a_string_including("Photo originals", "no longer has: 3"))
    expect(Rails.logger).to have_received(:error).with(a_string_including("Stored files", "no longer has: 2"))
  end

  it "is down for a stored file alone, as this app sets it" do
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(1)

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
  end
end
