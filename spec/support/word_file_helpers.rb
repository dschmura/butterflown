# A file in a memory's or a comment's words, as the editor leaves it once its upload through the community's route
# has finished.
module WordFileHelpers
  include PhotoHelpers

  def uploaded(by:, bytes: jpeg_with_location, content_type: "image/jpeg", filename: "dock.jpg")
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: filename, content_type: content_type,
      metadata: { WrittenWords::UPLOADED_BY => by.id })
  end
end

RSpec.configure { |config| config.include WordFileHelpers, type: :request }
