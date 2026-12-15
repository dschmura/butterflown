# A rich-text field with no upload route of its own offers no attachments: /docs/developer/stored-files.
module RichTextAttachments
  def rich_textarea_tag(name, value = nil, options = {}, &block)
    super(name, value, without_attachments_unless_uploadable(options), &block)
  end

  def rich_text_area_tag(name, value = nil, options = {}, &block)
    super(name, value, without_attachments_unless_uploadable(options), &block)
  end

  private
    def without_attachments_unless_uploadable(options)
      options = options.symbolize_keys
      data = options[:data].to_h.with_indifferent_access
      return options if data[:direct_upload_url].present? || options[:"data-direct-upload-url"].present? || options.key?(:attachments)

      options.merge(attachments: false, data: data.merge(direct_upload_url: ""))
    end
end

Rails.application.config.to_prepare do
  ActionText::TagHelper.prepend(RichTextAttachments) unless ActionText::TagHelper.include?(RichTextAttachments)
end
