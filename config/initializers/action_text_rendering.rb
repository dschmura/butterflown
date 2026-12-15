# A reader's page carries no attachment url, filename or filesize, and keeps a stored file's responsive image attributes. Runs after Lexxy sets its list.
Rails.application.config.after_initialize do
  allowed = ActionText::ContentHelper.allowed_attributes || Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_attributes
  ActionText::ContentHelper.allowed_attributes = (allowed - %w[url filename filesize]) | %w[srcset sizes loading]
end

# The editor draws a pre-stored-files image from its stripping representation, since the raw blob route refuses it.
Rails.application.config.to_prepare do
  ActionText::Attachment.prepend(RichTextImage::EditorUrl) unless ActionText::Attachment < RichTextImage::EditorUrl
end
