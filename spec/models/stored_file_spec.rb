require "rails_helper"

RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def attach_blob_as(stored_file, name, blob)
    stored_file.public_send(name).attach(blob)
    stored_file.save!
  end

  # A small blob whose recorded byte_size claims the size, so no example writes 50 MB.
  def blob_declared_at(byte_size, content_type: "application/pdf")
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("sample.pdf")), filename: "upload", content_type:, identify: false)
    blob.tap { it.update_column(:byte_size, byte_size) }
  end

  def sealed_blob_declared_at(byte_size) = blob_declared_at(byte_size, content_type: "application/octet-stream")

  # Sealed as the sealer saves one: its key's fingerprint changes with the upload.
  def build_sealed(kind, byte_size)
    build(:stored_file, kind:, upload: sealed_blob_declared_at(byte_size), original_key_fingerprint: "the sealing key")
  end

  def configure_pdf_size(size)
    config = StoredFiles.config.deep_dup.tap { it.pdf[:size] = size }
    allow(StoredFiles).to receive(:config).and_return(config)
  end

  describe "the largest upload, file and original it keeps" do
    it "keeps an upload larger than any type that's on allows, once a fork raises its PDF size above it" do
      upload_size = StoredFiles.largest_size + 10.megabytes
      configure_pdf_size(upload_size + 10.megabytes)

      stored_file = build_sealed("pdf", upload_size)

      expect(stored_file).to be_valid
    end

    it "refuses an upload one byte over the size a fork raised and the sealer's room" do
      raised = StoredFiles.largest_size + 10.megabytes
      configure_pdf_size(raised)

      stored_file = build_sealed("pdf", raised + 1.kilobyte + 1)

      expect(stored_file).not_to be_valid
      expect(stored_file.errors.where(:upload).map(&:type)).to eq([ :file_size_not_less_than_or_equal_to ])
    end

    it "keeps a cleaned file larger than any type that's on allows, once a fork raises its PDF size above it" do
      file_size = StoredFiles.largest_size + 10.megabytes
      configure_pdf_size(file_size + 10.megabytes)
      stored_file = build(:stored_file, kind: "pdf")

      stored_file.file.attach(blob_declared_at(file_size))

      expect(stored_file).to be_valid
    end

    it "keeps a sealed original of the largest upload, with room for what the sealer adds" do
      raised = StoredFiles.largest_size + 10.megabytes
      configure_pdf_size(raised)
      stored_file = build(:stored_file, kind: "pdf")

      stored_file.original.attach(sealed_blob_declared_at(raised + 1.kilobyte - 1))

      expect(stored_file).to be_valid
    end

    it "refuses an upload one byte over the largest size the app ships with and the sealer's room" do
      stored_file = build_sealed("pdf", StoredFiles.largest_size + 1.kilobyte + 1)

      expect(stored_file).not_to be_valid
      expect(stored_file.errors.where(:upload).map(&:type)).to eq([ :file_size_not_less_than_or_equal_to ])
    end
  end

  it "refuses a kind outside the list on :kind, before the database is asked" do
    stored_file = build(:stored_file, kind: "sound")

    expect(stored_file).not_to be_valid
    expect(stored_file.errors.where(:kind).map(&:type)).to eq([ :inclusion ])
  end

  it "lists only content types Marcel knows, for every kind" do
    unknown = StoredFile::CONTENT_TYPES_BY_KIND.values.flatten.reject { |type| Marcel::TYPE_EXTS.key?(type) || Marcel::MAGIC.any? { it.first == type } }

    expect(unknown).to eq([])
  end

  it "refuses a kind outside the list at the database" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:kind, "sound") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  %w[image pdf audio video caption].each do |kind|
    it "saves a row of kind #{kind}" do
      stored_file = build(:stored_file, kind:)

      stored_file.save!

      expect(stored_file.reload.kind).to eq(kind)
    end
  end

  def raw_photo = { io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg" }

  it "refuses a raw upload of every type each kind takes" do
    refusals = StoredFile::CONTENT_TYPES_BY_KIND.flat_map do |kind, types|
      types.map do |content_type|
        stored_file = build(:stored_file, kind:, uploader: nil, upload: { io: StringIO.new("plain bytes"), filename: "upload", content_type:, identify: false })
        stored_file.valid?
        stored_file.errors.where(:upload).map(&:type)
      end
    end

    expect(refusals).to all(eq([ :content_type_invalid ]))
  end

  it "says a raw upload isn't encrypted, whatever its type" do
    stored_file = build(:stored_file, upload: raw_photo)

    stored_file.valid?

    expect(stored_file.errors.full_messages).to eq([ "Upload isn't encrypted, so it can't be stored." ])
  end

  it "raises on a new row given a raw upload, and stores nothing" do
    uploader = create(:user)

    with_own_storage do |root|
      expect { StoredFile.create!(kind: "image", state: "waiting", uploader:, upload: raw_photo) }.to raise_error(ActiveRecord::RecordInvalid)

      expect(files_under(root)).to eq([])
    end
    expect([ StoredFile.count, ActiveStorage::Blob.count ]).to eq([ 0, 0 ])
  end

  it "stores nothing when a raw upload is attached to a saved row, and raises where the call can" do
    stored_file = create(:stored_file)

    with_own_storage do |root|
      expect { StoredFile.find(stored_file.id).update!(upload: raw_photo) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { StoredFile.find(stored_file.id).upload.attach!(raw_photo) }.to raise_error(ActiveRecord::RecordNotSaved)
      expect(StoredFile.find(stored_file.id).upload.attach(raw_photo)).to be_nil

      expect(files_under(root)).to eq([])
    end
    expect(stored_file.reload.upload).not_to be_attached
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  describe "raw bytes of the type a sealed upload has" do
    def unidentified = { io: StringIO.new("plain bytes"), filename: "upload" }

    def declared_sealed
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plain bytes"), filename: "upload", content_type: "application/octet-stream", identify: false).signed_id
    end

    def refused(stored_file)
      [ stored_file.errors.where(:upload).map(&:type), stored_file.errors.full_messages ]
    end

    def not_sealed = [ [ :not_sealed ], [ "Upload isn't encrypted, so it can't be stored." ] ]

    it "are refused on a new row when Active Storage can't tell what they are" do
      attributes = { kind: "image", state: "waiting", uploader: create(:user) }

      with_own_storage do |root|
        expect { StoredFile.create!(**attributes, upload: unidentified) }.to raise_error(ActiveRecord::RecordInvalid) { expect(refused(it.record)).to eq(not_sealed) }

        expect(files_under(root)).to eq([])
      end
      expect([ StoredFile.count, ActiveStorage::Blob.count ]).to eq([ 0, 0 ])
    end

    it "are refused on a saved row when Active Storage can't tell what they are" do
      stored_file = create(:stored_file)

      with_own_storage do |root|
        expect { stored_file.update!(upload: unidentified) }.to raise_error(ActiveRecord::RecordInvalid) { expect(refused(it.record)).to eq(not_sealed) }

        expect(files_under(root)).to eq([])
      end
      expect([ stored_file.reload.upload.attached?, ActiveStorage::Blob.count ]).to eq([ false, 0 ])
    end

    it "are refused on a new row as a blob's signed id" do
      attributes = { kind: "image", state: "waiting", uploader: create(:user) }

      expect { StoredFile.create!(**attributes, upload: declared_sealed) }.to raise_error(ActiveRecord::RecordInvalid) { expect(refused(it.record)).to eq(not_sealed) }
      expect([ StoredFile.count, ActiveStorage::Attachment.count ]).to eq([ 0, 0 ])
    end

    it "are refused on a saved row as a blob's signed id" do
      stored_file = create(:stored_file)

      expect { stored_file.update!(upload: declared_sealed) }.to raise_error(ActiveRecord::RecordInvalid) { expect(refused(it.record)).to eq(not_sealed) }
      expect(ActiveStorage::Attachment.count).to eq(0)
    end

    it "are refused in place of a sealed upload, which stays" do
      stored_file = StoredFile.create_sealed!(StringIO.new("first bytes"), kind: "image", state: "waiting", uploader: create(:user))

      expect { stored_file.update!(upload: unidentified) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(StoredFile.find(stored_file.id).opened_upload.read).to eq("first bytes")
    end

    it "are refused when the same save clears the fingerprint" do
      stored_file = StoredFile.create_sealed!(StringIO.new("first bytes"), kind: "image", state: "waiting", uploader: create(:user))

      expect { stored_file.update!(upload: unidentified, original_key_fingerprint: nil) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  it "takes a second sealed upload under the same key, on the same instance and on another" do
    stored_file = StoredFile.create_sealed!(StringIO.new("first bytes"), kind: "image", state: "waiting", uploader: create(:user))

    stored_file.seal_upload!(StringIO.new("second bytes"))
    expect(StoredFile.find(stored_file.id).opened_upload.read).to eq("second bytes")

    StoredFile.find(stored_file.id).seal_upload!(StringIO.new("third bytes"))
    expect(StoredFile.find(stored_file.id).opened_upload.read).to eq("third bytes")
  end

  it "takes the upload the editor sends after its row was made" do
    stored_file = create(:stored_file)

    StoredFile.find(stored_file.id).receive_upload!(StringIO.new("sent bytes"))

    expect(stored_file.reload.opened_upload.read).to eq("sent bytes")
  end

  it "lets an upload be removed or detached" do
    removed, detached = Array.new(2) { hold_raw_upload_from_before(create(:stored_file)) }

    removed.update!(upload: nil)
    detached.upload.detach
    detached.save!

    expect([ removed, detached ].map { it.reload.upload.attached? }).to eq([ false, false ])
  end

  describe "a row that still holds a raw upload from the version before" do
    it "can be updated, and keeps its upload" do
      stored_file = hold_raw_upload_from_before(create(:stored_file))

      StoredFile.find(stored_file.id).update!(description: "A harbour", uploader: create(:user))

      expect(stored_file.reload.description).to eq("A harbour")
      expect(stored_file.upload.download).to eq(fixture_bytes("gps.jpg"))
    end

    it "is claimed by a save, and made ready" do
      stored_file = hold_raw_upload_from_before(create(:stored_file))

      stored_file.claim!(holder: create(:user))
      stored_file.process(stored_file.reload.revision)

      expect(stored_file.reload.state).to eq("ready")
    end

    it "fails, its raw upload purged" do
      stored_file = hold_raw_upload_from_before(create(:stored_file, state: "processing"))
      raw = stored_file.upload.blob

      stored_file.fail_stuck!(stored_file.revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "stuck")
      expect(raw.service.exist?(raw.key)).to be(false)
    end

    it "is released, its raw upload purged" do
      stored_file = hold_raw_upload_from_before(create(:stored_file))
      raw = stored_file.upload.blob

      perform_enqueued_jobs { stored_file.release! }

      expect(StoredFile.exists?(stored_file.id)).to be(false)
      expect(raw.service.exist?(raw.key)).to be(false)
    end

    it "takes a sealed upload in its place" do
      stored_file = hold_raw_upload_from_before(create(:stored_file))

      stored_file.seal_upload!(StringIO.new("other bytes"))

      expect(stored_file.reload.opened_upload.read).to eq("other bytes")
    end
  end

  def uploaded_video(uploader:, state: "processing")
    StoredFile.create_sealed!(StringIO.new("video"), kind: "video", uploader:, state:)
  end

  it "takes a re-homed video, which has no uploader, whatever videos anyone else has waiting" do
    2.times { uploaded_video(uploader: create(:user)) }
    2.times { uploaded_video(uploader: nil) }

    rehomed = uploaded_video(uploader: nil)

    expect(rehomed).to be_persisted
  end

  it "refuses a row past its uploader's waiting cap before it has an upload, for each capped kind" do
    uploader = create(:user)

    refused = StoredFile::WAITING_LIMITS.map do |kind, limit|
      create_list(:stored_file, limit, kind:, uploader:)
      build(:stored_file, kind:, uploader:).tap(&:valid?)
    end

    expect(refused).to all(be_waiting_refused)
    expect(build(:stored_file, kind: "image", uploader:)).to be_valid
  end

  it "takes a sealed upload of the largest size, with room for what the sealer adds, for any kind" do
    sealed = StoredFile::CONTENT_TYPES_BY_KIND.keys.map do |kind|
      build_sealed(kind, StoredFiles.largest_size + 1.kilobyte)
    end

    expect(sealed).to all(be_valid)
  end

  it "never answers that no one's videos fill the queue, however many wait" do
    StoredFile::VIDEOS_WAITING_LIMIT.times { uploaded_video(uploader: nil) }

    expect(StoredFile.waiting_full?(nil, "video")).to be(false)
  end

  it "keeps caption types out of what the document upload route takes, and takes audio and video" do
    expect(StoredFile::UPLOAD_CONTENT_TYPES).not_to include(*StoredFile::CAPTION_CONTENT_TYPES)
    expect(StoredFile::UPLOAD_CONTENT_TYPES).to include(*StoredFile::AUDIO_CONTENT_TYPES, *StoredFile::VIDEO_CONTENT_TYPES)
  end

  describe "#seekable_chapters" do
    def chapters = [ { "start" => 0.0, "title" => "Opening" }, "not a chapter", 5, { "start" => -1 }, { "start" => 75.5, "title" => "Site tour" } ]

    it "answers each readable chapter's start and its time alone while the owner keeps the chapters hidden" do
      video = build(:stored_file, kind: "video", state: "ready", details: { "chapters" => chapters })

      expect(video.seekable_chapters).to eq([ [ 0.0, "0:00" ], [ 75.5, "1:15" ] ])
    end

    it "adds each title once the owner shows the chapters" do
      recording = build(:stored_file, kind: "audio", state: "ready", details: { "chapters" => chapters }, shown_details: [ "chapters" ])

      expect(recording.seekable_chapters).to eq([ [ 0.0, "0:00 Opening" ], [ 75.5, "1:15 Site tour" ] ])
    end

    it "answers none for a recording not yet ready, or for an image" do
      unready = build(:stored_file, kind: "video", state: "processing", details: { "chapters" => chapters })
      image = build(:stored_file, kind: "image", state: "ready", details: { "chapters" => chapters })

      expect([ unready.seekable_chapters, image.seekable_chapters ]).to eq([ [], [] ])
    end
  end

  describe "#document_dimensions" do
    it "keeps the size of an image no taller than a document draws one" do
      expect(build(:stored_file, width: 64, height: 48).document_dimensions).to eq([ 64, 48 ])
    end

    it "fits a taller image under that height, keeping its shape" do
      sizes = [ [ 1600, 1200 ], [ 600, 900 ], [ 1, 100_000 ] ].map { |width, height| build(:stored_file, width:, height:).document_dimensions }

      expect(sizes).to eq([ [ 683, 512 ], [ 341, 512 ], [ 1, 512 ] ])
    end

    it "answers none until processing has read both" do
      expect([ build(:stored_file, width: nil, height: 48), build(:stored_file, width: 64, height: nil) ].map(&:document_dimensions)).to eq([ nil, nil ])
    end
  end

  it "tells the editor a video with nothing attached yet is a video" do
    expect(build(:stored_file, kind: "video").attachable_content_type).to eq("video/*")
  end

  it "says a recording's length as minutes and seconds" do
    recording = build(:stored_file, kind: "audio", details: { "duration" => 191.6 })

    expect(recording.recording_length).to eq("3:12")
  end

  it "says a recording's length in hours past an hour" do
    recording = build(:stored_file, kind: "audio", details: { "duration" => 3725.4 })

    expect(recording.recording_length).to eq("1:02:05")
  end

  it "says no length until processing has read one" do
    recording = build(:stored_file, kind: "audio")

    expect(recording.recording_length).to be_nil
  end

  it "tells the editor a recording with nothing attached is a file" do
    recording = build(:stored_file, kind: "audio")

    expect(recording.attachable_content_type).to eq("audio/*")
  end

  it "answers every declared audio alias with a type the audio kind holds" do
    expect(StoredFile::AUDIO_TYPE_ALIASES.values).to all(satisfy { StoredFile::AUDIO_CONTENT_TYPES.include?(it) })
  end

  it "freezes the audio, video and caption type lists" do
    lists = [ StoredFile::AUDIO_CONTENT_TYPES, StoredFile::VIDEO_CONTENT_TYPES, StoredFile::CAPTION_CONTENT_TYPES ]

    expect(lists).to all(be_frozen)
  end

  it "takes video, with the limits the later steps read" do
    expect(StoredFiles.config.video).to include(enabled: true, size: 500.megabytes, seconds: 600, short_side: 1080, frames_per_second: 60)
    expect(StoredFiles.config.audio).to include(size: 100.megabytes, seconds: 1800)
    expect(StoredFiles.config.caption).to include(size: 1.megabyte)
  end

  describe "an upload of video" do
    it "is valid at 450 MB and refused one byte over the largest configured size, once video is on" do
      config = StoredFiles.config.deep_dup.tap { it.video[:enabled] = true }
      allow(StoredFiles).to receive(:config).and_return(config)
      fits = build_sealed("video", 450.megabytes)
      over = build_sealed("video", 501.megabytes)

      expect(fits).to be_valid
      expect(over).not_to be_valid
      expect(over.errors.where(:upload).map(&:type)).to eq([ :file_size_not_less_than_or_equal_to ])
    end
  end

  describe "a sealed original" do
    it "may be the largest configured size plus the sealer's room, and no more" do
      fits = build(:stored_file)
      fits.original.attach(sealed_blob_declared_at(StoredFiles.largest_size + 1.kilobyte - 1))
      over = build(:stored_file)
      over.original.attach(sealed_blob_declared_at(StoredFiles.largest_size + 1.kilobyte))

      expect(fits).to be_valid
      expect(over).not_to be_valid
    end
  end

  it "refuses a state outside the list at the database" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:state, "lost") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses half a holder at the database" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:holder_type, "Project") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses half a holder at the database, the other way round" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:holder_id, 1) }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses a blob already backing another stored file" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "file.png", content_type: "image/png")
    attach_blob_as(create(:stored_file), :file, blob)

    expect { attach_blob_as(create(:stored_file), :file, blob) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "keeps details encrypted at rest and readable through the model" do
    stored_file = create(:stored_file, details: { "GPSLatitude" => 42.1 })

    raw = described_class.connection.select_value("SELECT details FROM stored_files WHERE id = #{stored_file.id}")

    expect(raw).not_to include("GPSLatitude")
    expect(stored_file.reload.details).to eq({ "GPSLatitude" => 42.1 })
  end

  it "keeps the description encrypted at rest" do
    stored_file = create(:stored_file, description: "A secret caption")

    raw = described_class.connection.select_value("SELECT description FROM stored_files WHERE id = #{stored_file.id}")

    expect(raw).not_to include("secret caption")
    expect(stored_file.reload.description).to eq("A secret caption")
  end

  it "cleans a description however it is saved, as Details cleans a detail's text" do
    stored_file = create(:stored_file)

    stored_file.update!(description: "  A lighthouse‮ at\ndusk  ")

    expect(stored_file.reload.description).to eq("A lighthouse  at dusk")
  end

  it "saves a blank description as none" do
    stored_file = create(:stored_file, description: "A lighthouse")

    stored_file.update!(description: "   ")

    expect(stored_file.reload.description).to be_nil
  end

  it "an unclaimed file belongs to its uploader" do
    stored_file = create(:stored_file)
    other = create(:user)

    expect(stored_file.owner).to eq(stored_file.uploader)
    expect(stored_file.visible_to?(stored_file.uploader)).to be(true)
    expect(stored_file.visible_to?(other)).to be(false)
    expect(stored_file.original_for?(stored_file.uploader)).to be(true)
    expect(stored_file.original_for?(other)).to be(false)
  end

  it "asks its holder who owns it and who may see it" do
    workspace = create(:workspace)
    member = add_member(workspace)
    stored_file = create(:stored_file, holder: workspace, workspace: workspace)

    expect(stored_file.visible_to?(member.user)).to be(true)
    expect(stored_file.visible_to?(create(:user))).to be(false)
    expect(stored_file.owner).to eq(stored_file.uploader)
  end

  describe "#details_link_for?" do
    it "offers the link to the owner of a ready file" do
      stored_file = ready_stored_file

      expect(stored_file.details_link_for?(stored_file.uploader)).to be(true)
    end

    it "offers no link while the file is not ready" do
      stored_file = create(:stored_file, state: "processing")

      expect(stored_file.details_link_for?(stored_file.uploader)).to be(false)
    end

    it "offers no link to someone not signed in" do
      expect(ready_stored_file.details_link_for?(nil)).to be(false)
    end

    it "offers no link to anyone but the uploader" do
      stored_file = ready_stored_file(holder: create(:workspace))
      member = add_member(stored_file.holder)

      expect(stored_file.details_link_for?(member.user)).to be(false)
    end

    it "offers no link to an uploader who may no longer see the file" do
      stored_file = ready_stored_file(holder: create(:workspace))

      expect(stored_file.details_link_for?(stored_file.uploader)).to be(false)
    end
  end

  it "hides every detail until its owner shows it" do
    stored_file = create(:stored_file, details: { "taken_at" => "2024-06-15T14:30:00+02:00", "title" => "Harbour" })

    expect(stored_file.shown_details_hash).to eq({})

    stored_file.show_detail!("taken_at", by: stored_file.owner)

    expect(stored_file.reload.shown_details_hash).to eq("taken_at" => "2024-06-15T14:30:00+02:00")
  end

  it "hides a detail again when its owner hides it" do
    stored_file = create(:stored_file, details: { "title" => "Harbour" })
    stored_file.show_detail!("title", by: stored_file.owner)

    stored_file.hide_detail!("title", by: stored_file.owner)

    expect(stored_file.reload.shown_details_hash).to eq({})
  end

  it "refuses to show or hide a detail for anyone but the owner" do
    stored_file = create(:stored_file, details: { "title" => "Harbour" })
    other = create(:user)

    expect { stored_file.show_detail!("title", by: other) }.to raise_error(described_class::NotOwner)
    expect { stored_file.hide_detail!("title", by: other) }.to raise_error(described_class::NotOwner)
    expect(stored_file.reload.shown_details).to eq([])
  end

  it "refuses to show a detail it has no field for" do
    stored_file = create(:stored_file, details: { "make" => "TestCam" })

    expect { stored_file.show_detail!("make", by: stored_file.owner) }.to raise_error(ArgumentError)
    expect(stored_file.reload.shown_details).to eq([])
  end

  it "shows nothing when it has no details" do
    stored_file = create(:stored_file)

    expect(stored_file.shown_details_hash).to eq({})
  end

  it "refuses to delete a user who uploaded a file, naming it" do
    stored_file = create(:stored_file, holder: create(:workspace))
    uploader = stored_file.uploader

    expect(uploader.destroy).to be(false)
    expect(uploader.errors.full_messages.join).to include("stored files")
    expect(described_class.exists?(stored_file.id)).to be(true)
  end

  it "deletes a user whose only stored file is their own avatar" do
    user = create(:user)
    create(:stored_file, holder: user, uploader: user)

    expect(user.destroy).to be_truthy
  end

  it "names the kind of each content type an upload may declare, and none for any other" do
    kinds = %w[image/jpeg image/heic image/svg+xml application/pdf audio/mpeg text/html].map { StoredFile.kind_for(it) }

    expect(kinds).to eq([ "image", "image", "image", "pdf", "audio", nil ])
  end

  it "names the file type whose limits each content type an upload may declare falls under, and none for any other" do
    file_types = %w[image/jpeg image/heic image/svg+xml application/pdf audio/mpeg text/html].map { StoredFile.file_type_for(it) }

    expect(file_types).to eq([ :image, :image, :svg, :pdf, :audio, nil ])
  end
end
