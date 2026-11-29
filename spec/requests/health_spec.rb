require "rails_helper"

RSpec.describe "The health check at /up", type: :request do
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

  it "is down with 503 while any original's key is gone, saying how many and never which keys" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(3)
    allow(Rails.logger).to receive(:error)

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
    expect(response.media_type).to eq("text/plain")
    expect(response.body).to eq("Photo originals encrypted with a key this app no longer has: 3.")
    expect(response.body).not_to include(ActiveRecord::Encryption.config.primary_key.to_s)
    expect(Rails.logger).to have_received(:error).with(a_string_including("no longer has: 3", "Restore the old key")).once
  end

  it "counts once per process, however often it is asked, and logs a failure once" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(2)
    allow(Rails.logger).to receive(:error)

    3.times { get "/up" }

    expect(MemoryResource::Photo::Original).to have_received(:unreadable_count).once
    expect(Rails.logger).to have_received(:error).once
  end

  it "runs its one query on the first check, and none after" do
    first = queries_while { get "/up" }
    later = queries_while { get "/up" }

    expect([ first, later ]).to eq([ 1, 0 ])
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

  it "queries nothing when the app loads, so asset precompiles and db tasks never run it" do
    expect(queries_while { load Rails.root.join("app/controllers/health_controller.rb") }).to eq(0)
    expect(HealthController.instance_variable_get(:@unreadable_originals)).to be_nil
  end
end
