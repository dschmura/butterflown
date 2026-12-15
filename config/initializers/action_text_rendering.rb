# A reader's page carries no attachment url or filename. Runs after Lexxy sets its list; the editor's own HTML skips this sanitizer.
Rails.application.config.after_initialize do
  allowed = ActionText::ContentHelper.allowed_attributes || Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_attributes
  ActionText::ContentHelper.allowed_attributes = allowed - %w[url filename]
end

# The editor draws a pre-stored-files image from its stripping representation, since the raw blob route refuses it.
Rails.application.config.to_prepare do
  ActionText::Attachment.prepend(RichTextImage::EditorUrl) unless ActionText::Attachment < RichTextImage::EditorUrl
end
