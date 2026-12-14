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
      editor_messages_audio_limit_value: limits[:audio],
      editor_messages_video_limit_value: limits[:video],
      editor_messages_image_limit_label_value: number_to_human_size(limits[:image]),
      editor_messages_pdf_limit_label_value: number_to_human_size(limits[:pdf]),
      editor_messages_svg_limit_label_value: number_to_human_size(limits[:svg]),
      editor_messages_audio_limit_label_value: number_to_human_size(limits[:audio]),
      editor_messages_video_limit_label_value: number_to_human_size(limits[:video]),
      editor_messages_messages_value: editor_messages(limits)
    }
  end

  private

  # The refusal for a type names only what the workspace takes; its `%{name}` is the editor's to fill.
  def editor_messages(limits)
    kinds = %i[image pdf audio video].select { limits[it].to_i.positive? }
    phrase = kinds.map { t("stored_files.editor.kinds.#{it}") }.to_sentence(**t("stored_files.editor.kinds_sentence"))
    refusal = kinds.any? ? t("stored_files.editor.type_not_allowed", name: "%{name}", phrase:) : t("stored_files.editor.type_not_allowed_none", name: "%{name}")
    t("stored_files.editor").merge(type_not_allowed: refusal)
  end
end
