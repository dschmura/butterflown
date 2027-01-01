# A reader's page carries no attachment url, filename or filesize; it keeps a stored file's responsive image attributes, a
# recording's preload and folded transcript, a video's playsinline and its caption tracks. Runs after Lexxy sets its list.
Rails.application.config.after_initialize do
  allowed = ActionText::ContentHelper.allowed_attributes || Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_attributes
  tags = ActionText::ContentHelper.allowed_tags || Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_tags
  ActionText::ContentHelper.allowed_tags = tags | %w[track details summary]
  ActionText::ContentHelper.allowed_attributes = (allowed - %w[url filename filesize]) | %w[srcset sizes loading preload playsinline kind srclang label]

  # `preload` survives only as "none"; a poster or a track's src only as a stored file's served path, else it is dropped.
  # The lists are read at sanitizing time, since Lexxy sets its own after this runs.
  reader_scrubber = Class.new(Rails::HTML::PermitScrubber) do
    def initialize
      super
      self.tags = []
      self.attributes = []
    end

    def scrub(node)
      super.tap do
        next unless node.element?

        node["preload"] = "none" if node.key?("preload")
        served = { "video" => "poster", "track" => "src" }[node.name]
        node.remove_attribute(served) if served && node.key?(served) && !stored_file_path?(node[served])
      end
    end

    protected

    def stored_file_path?(value)
      return false if value.blank? || value.match?(/%2e/i)

      path, query = value.split("?", 2)
      return false unless path.match?(%r{\A/[^/\\\s][^\\\s]*\z}) && (query.nil? || query.match?(/\Asize=\d+\z/))

      Rails.application.routes.recognize_path(path).values_at(:controller, :action) == %w[stored_files show]
    rescue ActionController::RoutingError
      false
    end

    def allowed_node?(node) = ActionText::ContentHelper.allowed_tags.include?(node.name)

    def scrub_attribute?(name) = !ActionText::ContentHelper.allowed_attributes.include?(name)
  end
  ActionText::ContentHelper.scrubber = reader_scrubber.new
end

# The editor draws a pre-stored-files image from its stripping representation, since the raw blob route refuses it.
# One module for the life of the process: prepending it again after a reload does nothing.
editor_url = Module.new do
  def to_editor_attachment!
    super.tap do
      node["url"] = RichTextImage.editor_path(attachable) if attachable.is_a?(ActiveStorage::Blob) && attachable.variable?
    end
  end
end
Rails.application.config.to_prepare { ActionText::Attachment.prepend(editor_url) }

# Action Text finds a text's files in one query. Each then knows the others, so what draws them is read together too.
stored_files_found_together = Module.new do
  def from_attachable_sgids(...)
    super.tap do |found|
      stored_files = found.values.grep(StoredFile)
      stored_files.each { |stored_file| stored_file.found_with = stored_files }
    end
  end
end
Rails.application.config.to_prepare { ActionText::Attachable.singleton_class.prepend(stored_files_found_together) }
