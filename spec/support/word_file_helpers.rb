# A file in a memory's or a comment's words, as the editor leaves it once its upload through the community's route
# has finished.
module WordFileHelpers
  include PhotoHelpers
  include StoredFileFixtures

  def uploaded_into(community, by:, fixture: "gps.jpg", kind: "image")
    FactoryBot.create(:stored_file, uploader: by, workspace: community, kind: kind).seal_upload!(StringIO.new(fixture_bytes(fixture)))
  end

  # A file kept in words before stored files: a bare blob, marked with its uploader.
  def older_upload(by:, bytes: jpeg_with_location, content_type: "image/jpeg", filename: "dock.jpg")
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: filename, content_type: content_type,
      metadata: { WrittenWords::UPLOADED_BY => by.id })
  end

  def file_node(file, **attributes)
    ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: file.attachable_sgid, "content-type": "image/jpeg", **attributes)
  end

  # A file as a part of its own, as the form sends it.
  def file_part(file, **node) = { kind: "file", words: file_node(file, **node) }

  def words_with(*files, text: "The dock.") = "<p>#{text}</p>#{files.map { |file| file_node(file) }.join}"

  def memory_with_words(community, author, words, visibility: "community")
    community.post_memory(author: author, resources: [ { kind: "written_reflection", words: words } ], visibility: visibility)
  end

  def finish_preparing(stored_file)
    stored_file.reload
    stored_file.process(stored_file.revision)
    stored_file.reload
  end

  def files_named_in(record) = ActionText::RichText.uncached { record.class.find(record.id).words.body.attachables }
end

RSpec.configure do |config|
  config.include WordFileHelpers, type: :request
  config.include WordFileHelpers, word_files: true
end
