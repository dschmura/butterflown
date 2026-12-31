require "rails_helper"

RSpec.describe "Sending a stored file's upload", type: :request do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def waiting_file(uploader: create(:user), **) = create(:stored_file, uploader:, **)

  def address_for(stored_file, bytes = fixture_bytes("gps.jpg"), byte_size: bytes.bytesize, checksum: OpenSSL::Digest::MD5.base64digest(bytes))
    declared = StoredFile::DeclaredUpload.new(stored_file_id: stored_file.id, byte_size:, checksum:)
    stored_file_upload_path(token: declared.token)
  end

  def send_bytes(address, bytes = fixture_bytes("gps.jpg"), type: "image/jpeg", **)
    put address, params: bytes, headers: { "Content-Type" => type, "Accept" => "*/*" }, **
  end

  def opened(stored_file) = stored_file.opened_upload.read

  def expect_still_waiting(stored_file)
    expect(stored_file.reload).to be_awaiting_upload
    expect(stored_file.original_key_fingerprint).to be_nil
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  # What a request logs at every level, as production would write it.
  def logged
    written = StringIO.new
    logger = ActiveSupport::Logger.new(written)
    Rails.logger.broadcast_to(logger)
    yield
    written.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  def with_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "seals the uploader's bytes and answers no content, the file still waiting" do
    stored_file = waiting_file
    sign_in(stored_file.uploader)

    send_bytes(address_for(stored_file))

    expect(response).to have_http_status(:no_content)
    expect(response.body).to be_empty
    expect(stored_file.reload).to be_upload_sealed
    expect(stored_file.state).to eq("waiting")
    expect(opened(stored_file)).to eq(fixture_bytes("gps.jpg"))
  end

  it "never writes the bytes as sent to storage" do
    stored_file = waiting_file
    sign_in(stored_file.uploader)

    with_own_storage do |root|
      send_bytes(address_for(stored_file))

      expect(files_under(root).size).to eq(1)
      expect(files_holding(fixture_bytes("gps.jpg").byteslice(0, 64), root)).to be_empty
    end
  end

  it "takes an upload that was six minutes on the way" do
    stored_file = waiting_file
    address = address_for(stored_file)
    sign_in(stored_file.uploader)

    travel_to(6.minutes.from_now) { send_bytes(address) }

    expect(response).to have_http_status(:no_content)
  end

  describe "who may send" do
    it "is not found for another signed-in user, as for a token that names nothing" do
      stored_file = waiting_file
      sign_in(create(:user))

      send_bytes(address_for(stored_file))
      someone_elses = [ response.status, response.body ]
      send_bytes(stored_file_upload_path(token: "nothing"))

      expect(someone_elses).to eq([ 404, "" ])
      expect([ response.status, response.body ]).to eq(someone_elses)
      expect_still_waiting(stored_file)
    end

    it "is not found for another user even once the upload is in, so its state is never told" do
      stored_file = waiting_file
      stored_file.receive_upload!(StringIO.new("plain bytes"))
      sign_in(create(:user))

      send_bytes(address_for(stored_file))

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for an altered, missing or expired token" do
      stored_file = waiting_file
      address = address_for(stored_file)
      sign_in(stored_file.uploader)

      statuses = [ "#{address}x", stored_file_upload_path, stored_file_upload_path(token: [ "a" ]) ].map { send_bytes(it) }
      expired = travel_to(61.minutes.from_now) { send_bytes(address) }

      expect([ *statuses, expired ]).to eq([ 404 ] * 4)
      expect_still_waiting(stored_file)
    end

    it "is not found once the file is gone" do
      stored_file = waiting_file
      address = address_for(stored_file)
      sign_in(stored_file.uploader)
      stored_file.destroy!

      send_bytes(address)

      expect(response).to have_http_status(:not_found)
    end

    it "is unauthorized for someone signed out, keeping the page they go back to once signed in" do
      stored_file = waiting_file
      get edit_settings_profile_path

      send_bytes(address_for(stored_file))

      expect([ response.status, response.body ]).to eq([ 401, "" ])
      expect(session[:return_to_after_authenticating]).to eq(edit_settings_profile_path)
      expect_still_waiting(stored_file)
    end

    it "saves no page to go back to when there was none" do
      send_bytes(address_for(waiting_file))

      expect(response).to have_http_status(:unauthorized)
      expect(session[:return_to_after_authenticating]).to be_nil
    end

    it "is unauthorized for a suspended uploader, saving no page to go back to" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      stored_file.uploader.suspend!(by: create(:user))

      send_bytes(address_for(stored_file))

      expect([ response.status, response.body ]).to eq([ 401, "" ])
      expect(session[:return_to_after_authenticating]).to be_nil
      expect_still_waiting(stored_file)
    end

    it "is forbidden, not redirected to a page the client would take for success, until the code of conduct is accepted" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      allow(Rails.configuration.x.code_of_conduct).to receive(:required).and_return(true)

      send_bytes(address_for(stored_file))

      expect(response).to have_http_status(:forbidden)
      expect_still_waiting(stored_file)
    end

    it "needs no CSRF token or same-origin header, since the signed address stands in for one" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      https!

      with_forgery_protection { send_bytes(address_for(stored_file)) }

      expect(response).to have_http_status(:no_content)
    end
  end

  describe "bytes that are not the ones declared" do
    it "refuses more than were declared as too large, whatever Content-Length says, then takes the full file" do
      stored_file = waiting_file
      address = address_for(stored_file)
      over = "#{fixture_bytes("gps.jpg")}x"
      sign_in(stored_file.uploader)

      statuses = [ over.bytesize, 1, 0, -1, nil ].map { |length| send_bytes(address, over, env: { "CONTENT_LENGTH" => length&.to_s }) }

      expect(statuses).to eq([ 413 ] * 5)
      expect(response.body).to be_empty
      expect_still_waiting(stored_file)
      expect(send_bytes(address)).to eq(204)
    end

    it "refuses an honest Content-Length over the declared size before reading a byte" do
      stored_file = waiting_file
      address = address_for(stored_file)
      over = "#{fixture_bytes("gps.jpg")}x"
      sign_in(stored_file.uploader)
      allow(Tempfile).to receive(:create).and_call_original

      send_bytes(address, over)

      expect(response).to have_http_status(:content_too_large)
      expect(Tempfile).not_to have_received(:create)
    end

    it "takes matching bytes whose Content-Length says fewer" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)

      send_bytes(address_for(stored_file), env: { "CONTENT_LENGTH" => "1" })

      expect(response).to have_http_status(:no_content)
      expect(opened(stored_file.reload)).to eq(fixture_bytes("gps.jpg"))
    end

    it "refuses fewer bytes, or another checksum, as unprocessable, then takes the full file" do
      stored_file = waiting_file
      address = address_for(stored_file)
      bytes = fixture_bytes("gps.jpg")
      sign_in(stored_file.uploader)

      statuses = [ bytes.byteslice(0..-2), "x" * bytes.bytesize, "" ].map { send_bytes(address, it) }

      expect(statuses).to eq([ 422 ] * 3)
      expect(response.body).to be_empty
      expect_still_waiting(stored_file)
      expect(send_bytes(address)).to eq(204)
    end
  end

  describe "a file that has its upload, or has moved on" do
    it "says so before it looks at the bytes" do
      stored_file = waiting_file
      address = address_for(stored_file)
      sign_in(stored_file.uploader)
      stored_file.receive_upload!(StringIO.new("earlier bytes"))

      statuses = [ "#{fixture_bytes("gps.jpg")}x", "other bytes" ].map { send_bytes(address, it) }

      expect(statuses).to eq([ 409, 409 ])
    end

    it "refuses a second send, keeping the first bytes" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      send_bytes(address_for(stored_file))

      send_bytes(address_for(stored_file, "other bytes"), "other bytes")

      expect(response).to have_http_status(:conflict)
      expect(response.body).to be_empty
      expect(opened(stored_file.reload)).to eq(fixture_bytes("gps.jpg"))
    end

    it "refuses a file a document claimed while its upload was on the way" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      stored_file.claim!(holder: create(:document))

      send_bytes(address_for(stored_file))

      expect(response).to have_http_status(:conflict)
      expect(stored_file.reload.upload).not_to be_attached
    end

    it "refuses the send that loses a race, keeping the bytes that landed first" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      allow(StoredFile::Original).to receive(:encrypt_file).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { StoredFile.find(stored_file.id).receive_upload!(StringIO.new("earlier bytes")) }
      end

      send_bytes(address_for(stored_file))

      expect(response).to have_http_status(:conflict)
      expect(opened(stored_file.reload)).to eq("earlier bytes")
    end
  end

  it "surfaces storage refusing the bytes, then takes the full file at the same address" do
    stored_file = waiting_file
    address = address_for(stored_file)
    sign_in(stored_file.uploader)
    refuse_sealed_bytes

    perform_enqueued_jobs { expect { send_bytes(address) }.to raise_error(Errno::ENOSPC) }

    expect_still_waiting(stored_file)
    accept_sealed_bytes
    expect(send_bytes(address)).to eq(204)
    expect(opened(stored_file.reload)).to eq(fixture_bytes("gps.jpg"))
  end

  it "stores nothing when no key can seal the bytes" do
    stored_file = waiting_file
    sign_in(stored_file.uploader)
    allow(StoredFile::Original).to receive(:encrypt_file).and_raise(ActiveRecord::Encryption::Errors::Configuration)

    with_own_storage do |root|
      expect { send_bytes(address_for(stored_file)) }.to raise_error(ActiveRecord::Encryption::Errors::Configuration)

      expect(files_under(root)).to be_empty
    end
    expect_still_waiting(stored_file)
  end

  it "logs the address with its token filtered, from the path and from the parameters" do
    stored_file = waiting_file
    address = address_for(stored_file)
    sign_in(stored_file.uploader)

    lines = logged { send_bytes(address) }

    expect(lines).to include("/files/upload?token=[FILTERED]", %("token" => "[FILTERED]"))
    expect(lines).not_to include(address.split("token=").last, Rack::Utils.unescape(address.split("token=").last))
  end

  describe "how often one person may send" do
    # The test cache keeps nothing, so the sends are counted in a store of its own.
    def count_sends_in_memory
      counts = ActiveSupport::Cache::MemoryStore.new
      allow(Rails.cache).to receive(:increment) { |*args, **options| counts.increment(*args, **options) }
    end

    it "takes three sends for every file the budget allows, then refuses the next" do
      sign_in(create(:user))
      count_sends_in_memory

      statuses = Array.new(StoredFile::NewFileBudget::LIMIT * 3 + 1) { send_bytes(stored_file_upload_path(token: "nothing")) }

      expect(statuses.tally).to eq(404 => 60, 429 => 1)
      expect(statuses.last).to eq(429)
    end

    it "spends none of the budget of new files" do
      stored_file = waiting_file
      sign_in(stored_file.uploader)
      counts = ActiveSupport::Cache::MemoryStore.new
      allow(Rails.cache).to receive(:increment) { |*args, **options| counts.increment(*args, **options) }

      send_bytes(address_for(stored_file))

      expect(response).to have_http_status(:no_content)
      expect(counts.read(StoredFile::NewFileBudget.key_for(stored_file.uploader))).to be_nil
    end
  end

  describe "when several files were declared while there was room for one" do
    def cap_storage_at(bytes) = allow(StoredFiles.config).to receive(:workspace_storage).and_return(bytes)

    it "takes the first and refuses the second, storing nothing for it" do
      bytes = fixture_bytes("gps.jpg")
      uploader, workspace = create(:user), create(:workspace)
      first, second = Array.new(2) { waiting_file(uploader:, workspace:) }
      cap_storage_at(bytes.bytesize * 3 / 2)
      sign_in(uploader)

      statuses = [ first, second ].map { send_bytes(address_for(it)) }

      expect(statuses).to eq([ 204, 507 ])
      expect(second.reload).to be_awaiting_upload
      expect(ActiveStorage::Blob.count).to eq(1)
    end

    it "still cleans a file that took the last of the room" do
      bytes = fixture_bytes("gps.jpg")
      stored_file = waiting_file(workspace: create(:workspace))
      cap_storage_at(bytes.bytesize)
      sign_in(stored_file.uploader)

      send_bytes(address_for(stored_file))
      stored_file.reload.process(stored_file.begin_processing!)

      expect(stored_file.reload.state).to eq("ready")
      expect(stored_file.workspace.storage_used).to be > bytes.bytesize
    end
  end
end
