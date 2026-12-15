module EditorMessagesHelper
  def editor_messages_data(workspace)
    limits = RichTextUploadsController.editor_limits(workspace)
    {
      controller: "editor-messages",
      action: "lexxy:file-accept->editor-messages#refuse lexxy:upload-end->editor-messages#uploaded",
      editor_messages_types_value: limits[:types],
      editor_messages_image_limit_value: limits[:image],
      editor_messages_pdf_limit_value: limits[:pdf],
      editor_messages_svg_limit_value: limits[:svg],
      editor_messages_image_limit_label_value: number_to_human_size(limits[:image]),
      editor_messages_pdf_limit_label_value: number_to_human_size(limits[:pdf]),
      editor_messages_svg_limit_label_value: number_to_human_size(limits[:svg]),
      editor_messages_messages_value: t("stored_files.editor")
    }
  end
end
