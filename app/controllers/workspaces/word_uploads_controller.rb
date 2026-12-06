module Workspaces
  # Images, PDFs and audio for a memory's words, from someone who may post or reflect in this community, each
  # marked with who uploaded it. See /docs/developer/memories.
  class WordUploadsController < DirectUploadsController
    include WorkspaceScoped

    def create
      authorize @workspace, :upload_into_words?
      super
    end

    private

    def allowed_content_types = MemoryResource::Words::FILE_TYPES

    def max_byte_size = MemoryResource::Words.max_bytes_for(blob_args[:content_type])

    def blob_args
      @word_blob_args ||= super.then { |args| args.merge(metadata: args.fetch(:metadata, {}).merge(MemoryResource::Words::UPLOADED_BY => Current.user.id)) }
    end
  end
end
