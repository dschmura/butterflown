module Workspaces
  # A file in a memory's or a comment's words, for whoever can see them or an admin reviewing them; an upload in no words yet,
  # for its uploader alone. Images go out with their metadata stripped. See /docs/developer/memories.
  class WordFilesController < ApplicationController
    include WorkspaceScoped
    include OpenItemsAboutAPart

    # Shown as uploaded: the browser can draw these, and any other image is drawn as a JPEG.
    DRAWN_AS_IS = %w[image/png image/gif image/webp image/jpeg].freeze
    LONGEST_SIDE = 2000

    skip_after_action :prevent_authenticated_html_caching

    def show
      blob = ActiveStorage::Blob.find_signed(params[:id])
      return head(:not_found) unless blob && servable?(blob)

      send_word_file(blob)
    end

    private

    def servable?(blob)
      parts = holding(blob, MemoryResource)
      comments = holding(blob, Comment)
      if parts.empty? && comments.empty?
        return blob.attachments.none? && blob.metadata[WrittenWords::UPLOADED_BY] == Current.user.id
      end

      MemoryResource.visible_to(Current.user).exists?(id: parts.map(&:id)) || Comment.visible_to(Current.user).exists?(id: comments.map(&:id)) ||
        (parts + comments).any? { |holder| reviewable_item_about(holder) }
    end

    # The written parts, or the comments, in this community whose words hold the file.
    def holding(blob, model)
      rich_texts = ActiveStorage::Attachment.where(blob: blob, record_type: "ActionText::RichText", name: "embeds").select(:record_id)
      words = ActionText::RichText.where(id: rich_texts, record_type: model.name, name: "words").select(:record_id)
      model.joins(:memory).where(memories: { workspace_id: @workspace.id }, id: words).to_a
    end

    # A plain name: the file's own could say who uploaded it, and an anonymous author must stay unnamed.
    def send_word_file(blob)
      response.headers["Cache-Control"] = "private, no-store"
      response.headers["X-Content-Type-Options"] = "nosniff"
      bytes, type = blob.image? ? drawn(blob) : [ blob.download, blob.content_type ]
      disposition = blob.content_type == "application/pdf" ? "attachment" : "inline"
      extension = blob.image? ? ".#{image_extension(type)}" : blob.filename.extension_with_delimiter
      response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: disposition, filename: "file#{extension}")
      response.content_type = type
      response.charset = false
      self.response_body = Enumerator.new { |out| out << bytes }
    end

    def drawn(blob)
      type = DRAWN_AS_IS.include?(blob.content_type) ? blob.content_type : "image/jpeg"
      variant = blob.variant(resize_to_limit: [ LONGEST_SIDE, LONGEST_SIDE ], format: image_extension(type),
        saver: { strip: true })
      [ variant.processed.download, type ]
    end

    def image_extension(type) = type.delete_prefix("image/").sub("jpeg", "jpg")
  end
end
