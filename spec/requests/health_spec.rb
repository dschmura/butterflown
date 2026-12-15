require "rails_helper"

RSpec.describe "GET /up", type: :request do
  before { HealthController.forget_unreadable_originals! }
  after { HealthController.forget_unreadable_originals! }

  def configure_health_check(fail_when_unreadable: nil)
    options = StoredFiles.config.dup
    options.delete(:unreadable_originals_fail_health_check)
    options.unreadable_originals_fail_health_check = fail_when_unreadable unless fail_when_unreadable.nil?
    allow(StoredFiles).to receive(:config).and_return(options)
  end

  def sentence(count) = format(DeployCheck::ORIGINALS_REFUSAL, environment: Rails.env, count:)

  it "answers 200 and logs the problem as an error when originals are unreadable and the setting is off" do
    configure_health_check(fail_when_unreadable: false)
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(1)
    allow(Rails.logger).to receive(:error)

    get "/up"

    expect(response).to have_http_status(:ok)
    expect(Rails.logger).to have_received(:error).with(sentence(1))
  end

  it "reads a config file without the setting as off" do
    configure_health_check
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(1)

    get "/up"

    expect(response).to have_http_status(:ok)
  end

  it "answers 503 with nothing about the cause when originals are unreadable and the setting is on" do
    configure_health_check(fail_when_unreadable: true)
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(1)

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
    expect(response.body).to eq("Service unavailable")
  end

  it "answers 200 when every key is held and the setting is on" do
    configure_health_check(fail_when_unreadable: true)
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(0)

    get "/up"

    expect(response).to have_http_status(:ok)
  end

  it "answers 200 through the real count when no encryption key is configured and nothing is sealed" do
    configure_health_check(fail_when_unreadable: false)
    config = ActiveRecord::Encryption.config
    kept = config.primary_key
    config.primary_key = nil

    get "/up"

    expect(response).to have_http_status(:ok)
  ensure
    config.primary_key = kept
  end

  it "counts once for two requests" do
    configure_health_check(fail_when_unreadable: false)
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(0)

    2.times { get "/up" }

    expect(StoredFile::Original).to have_received(:unreadable_count).once
  end

  it "answers 200 and logs the error when the count fails and the setting is off" do
    configure_health_check(fail_when_unreadable: false)
    allow(StoredFile::Original).to receive(:unreadable_count).and_raise(ActiveRecord::StatementInvalid, "locked")
    allow(Rails.logger).to receive(:error)

    get "/up"

    expect(response).to have_http_status(:ok)
    expect(Rails.logger).to have_received(:error).with(/locked/)
  end

  it "answers an error status when the count fails and the setting is on, and counts again on the next request" do
    configure_health_check(fail_when_unreadable: true)
    allow(StoredFile::Original).to receive(:unreadable_count).and_raise(ActiveRecord::StatementInvalid, "locked")

    2.times { get "/up" }

    expect(response).to have_http_status(:service_unavailable)
    expect(StoredFile::Original).to have_received(:unreadable_count).twice
  end
end
