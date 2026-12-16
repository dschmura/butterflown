require "rails_helper"

RSpec.describe "Stored file timings" do
  include StoredFileFixtures

  def lines_logged
    written = StringIO.new
    logger = ActiveSupport::Logger.new(written, level: :info)
    Rails.logger.broadcast_to(logger)
    yield
    written.string.lines(chomp: true).grep(/\A(Sealed|Cleaned) stored file/)
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  def events_published(&)
    published = []
    ActiveSupport::Notifications.subscribed(->(event) { published << event }, /\A(seal|clean)\.stored_file\z/, &)
    published
  end

  def with_a_failing_subscriber(name, error = "the subscriber broke", &)
    ActiveSupport::Notifications.subscribed(->(_event) { raise error }, name, &)
  end

  def line(done, stored_file, bytes) = /\A#{done} stored file #{stored_file.id}: image, #{bytes} bytes, \d+\.\d ms\z/

  it "logs one line for the sealing and one for the cleaning, with nothing but the id, kind, size and time" do
    bytes = fixture_bytes("gps.jpg")
    stored_file = create(:stored_file, details: { "filename" => "holiday.jpg" })

    lines = lines_logged do
      stored_file.seal_upload!(StringIO.new(bytes))
      stored_file.process(stored_file.begin_processing!)
    end

    expect(stored_file.reload.state).to eq("ready")
    expect(lines).to match([ line("Sealed", stored_file, bytes.bytesize), line("Cleaned", stored_file, bytes.bytesize) ])
  end

  it "gives a subscriber the id, kind and size, and the time as the event's own" do
    bytes = fixture_bytes("gps.jpg")
    stored_file = create(:stored_file)

    events = events_published do
      stored_file.seal_upload!(StringIO.new(bytes))
      stored_file.process(stored_file.begin_processing!)
    end

    expect(events.map(&:name)).to eq(%w[seal.stored_file clean.stored_file])
    expect(events.map(&:payload)).to all(eq(id: stored_file.id, kind: "image", bytes: bytes.bytesize))
    expect(events.map(&:duration)).to all(be_positive)
  end

  it "logs the size of an upload sealed from a file on disk" do
    path = Rails.root.join("spec/fixtures/files/stored_files/gps.jpg")
    stored_file = create(:stored_file)

    lines = lines_logged { File.open(path, "rb") { |io| stored_file.seal_upload!(io) } }

    expect(lines).to match([ line("Sealed", stored_file, File.size(path)) ])
  end

  it "logs the sealing the job does for a raw upload from before" do
    bytes = fixture_bytes("gps.jpg")
    stored_file = hold_raw_upload_from_before(create(:stored_file), bytes)

    lines = lines_logged { stored_file.process(stored_file.begin_processing!) }

    expect(lines).to match([ line("Cleaned", stored_file, bytes.bytesize), line("Sealed", stored_file, bytes.bytesize) ])
  end

  it "logs no line for a sealing that raises" do
    stored_file = create(:stored_file)
    allow(StoredFile::Original).to receive(:encrypt).and_raise(OpenSSL::Cipher::CipherError)

    lines = lines_logged do
      expect { stored_file.seal_upload!(StringIO.new("bytes")) }.to raise_error(OpenSSL::Cipher::CipherError)
    end

    expect(lines).to eq([])
  end

  it "logs no line for a cleaning that refuses the file" do
    stored_file, revision = processing_upload("not an image")

    lines = lines_logged { stored_file.process(revision) }

    expect(stored_file.reload.state).to eq("failed")
    expect(lines).to eq([])
  end

  it "keeps the upload when a subscriber fails, and reports the failure" do
    allow(Rails.error).to receive(:report)
    stored_file = create(:stored_file)

    with_a_failing_subscriber("seal.stored_file") { stored_file.seal_upload!(StringIO.new("bytes")) }

    expect(stored_file.reload).to be_upload_sealed
    expect(Rails.error).to have_received(:report).with(having_attributes(message: "the subscriber broke"), hash_including(context: { stored_file_id: stored_file.id }))
  end

  it "keeps the upload, and reports the failure, when a subscriber calls something not implemented" do
    allow(Rails.error).to receive(:report)
    stored_file = create(:stored_file)

    with_a_failing_subscriber("seal.stored_file", NotImplementedError) { stored_file.seal_upload!(StringIO.new("bytes")) }

    expect(stored_file.reload).to be_upload_sealed
    expect(Rails.error).to have_received(:report).with(an_instance_of(NotImplementedError), hash_including(context: { stored_file_id: stored_file.id }))
  end

  it "finishes the job when a subscriber fails" do
    stored_file, revision = processing_upload

    with_a_failing_subscriber("clean.stored_file") { stored_file.process(revision) }

    expect(stored_file.reload.state).to eq("ready")
  end

  it "logs a sealing once after the app's code is reloaded" do
    stored_file = create(:stored_file)
    Rails.application.reloader.prepare!

    lines = lines_logged { stored_file.seal_upload!(StringIO.new("bytes")) }

    expect(lines.size).to eq(1)
  end
end
