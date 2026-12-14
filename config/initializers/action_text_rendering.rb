# A reader's page carries no attachment url, filename or filesize; it keeps a stored file's responsive image attributes, a
# recording's preload, a video's playsinline and its caption tracks. Runs after Lexxy sets its list.
Rails.application.config.after_initialize do
  allowed = ActionText::ContentHelper.allowed_attributes || Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_attributes
  tags = ActionText::ContentHelper.allowed_tags || Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_tags
  ActionText::ContentHelper.allowed_tags = tags | %w[track]
  ActionText::ContentHelper.allowed_attributes = (allowed - %w[url filename filesize]) | %w[srcset sizes loading preload playsinline kind srclang label]

  # `preload` is kept for a recording's player, and only as "none": any other value on any element is rewritten.
  # The lists are read at sanitizing time, since Lexxy sets its own after this runs.
  preload_none = Class.new(Rails::HTML::PermitScrubber) do
    def initialize
      super
      self.tags = []
      self.attributes = []
    end

    def scrub(node) = super.tap { node["preload"] = "none" if node.element? && node.key?("preload") }

    protected

    def allowed_node?(node) = ActionText::ContentHelper.allowed_tags.include?(node.name)

    def scrub_attribute?(name) = !ActionText::ContentHelper.allowed_attributes.include?(name)
  end
  ActionText::ContentHelper.scrubber = preload_none.new
end

# The editor draws a pre-stored-files image from its stripping representation, since the raw blob route refuses it.
Rails.application.config.to_prepare do
  ActionText::Attachment.prepend(RichTextImage::EditorUrl) unless ActionText::Attachment < RichTextImage::EditorUrl
end
