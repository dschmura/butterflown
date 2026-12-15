# frozen_string_literal: true

# The stored files fixtures' bytes, and a file made ready from them, shared by the stored file specs.
module StoredFileFixtures
  def fixture_bytes(name) = File.binread(Rails.root.join("spec/fixtures/files/stored_files", name))

  # Taken through the real job, so its file, sized copies and sealed original are what serving sees.
  def ready_stored_file(fixture = "gps.jpg", **attributes)
    stored_file = FactoryBot.create(:stored_file, **attributes)
    stored_file.upload.attach(io: StringIO.new(fixture_bytes(fixture)), filename: "upload", content_type: "image/jpeg")
    stored_file.process(stored_file.begin_processing!)
    stored_file.reload
  end

  # Request specs: the serving route for a stored file, by its signed id.
  def served_path(stored_file, **params) = stored_file_path(stored_file.signed_id(purpose: :stored_file), **params)
end
