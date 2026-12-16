# A rich text's bare image blob, from before stored files, as readers and the editor fetch it: metadata stripped,
# named file.<ext>. The stock routes refuse it any other way. See /docs/developer/stored-files.
module RichTextImage
  EDITOR_SIZE = [ 1024, 768 ].freeze

  # Reloading clears it, so it is set in a to_prepare block. See /docs/developer/rich-text-images.
  singleton_class.attr_accessor :editor_address

  module_function

  def path(blob, size)
    variation = ActiveStorage::Variation.wrap(resize_to_limit: size, saver: { strip: true })
    Rails.application.routes.url_helpers.rails_blob_representation_path(blob.signed_id, variation.key, "file#{blob.filename.extension_with_delimiter}", only_path: true)
  end

  def editor_path(blob) = editor_address&.call(blob).presence || path(blob, EDITOR_SIZE)

  # Prepended into ActionText::Attachment: only the HTML handed to the editor changes, never the stored body.
  module EditorUrl
    def to_editor_attachment!
      super.tap do
        node["url"] = RichTextImage.editor_path(attachable) if attachable.is_a?(ActiveStorage::Blob) && attachable.variable?
      end
    end
  end
end
