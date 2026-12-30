module EditorMessagesHelper
  # `asks` is for a member's own words, where the site admins may allow a longer video. See /docs/developer/longer-videos.
  def editor_messages_data(workspace, asks: false)
    limits = RichTextUploadsController.editor_limits(workspace)
    seconds = workspace ? workspace.file_limit(:video, :seconds) : StoredFiles.config.video[:seconds]
    limits[:video], seconds = video_limits_for(Current.user, workspace).values_at(:size, :seconds) if asks && limits[:video].positive?
    {
      controller: "editor-messages video-preview",
      action: "lexxy:file-accept->editor-messages#refuse lexxy:upload-end->editor-messages#uploaded " \
              "lexxy:upload-start->video-preview#start lexxy:upload-end->video-preview#finish",
      video_preview_caption_value: t("stored_files.editor.add_caption"),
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
      editor_messages_video_seconds_value: seconds || 0,
      editor_messages_messages_value: editor_messages(limits),
      **(asks ? asking_for_a_longer_video(workspace) : {})
    }
  end

  private

  def asking_for_a_longer_video(workspace)
    return {} if !policy(workspace).ask_for_longer_video? || longer_video_ready?(Current.user, workspace)

    { editor_messages_ask_url_value: new_workspace_longer_video_request_path(workspace),
      editor_messages_longest_seconds_value: LongerVideos.seconds, editor_messages_longest_size_value: LongerVideos.bytes }
  end

  # The refusal for a type names only what the workspace takes; its `%{name}` is the editor's to fill.
  def editor_messages(limits)
    kinds = %i[image pdf audio video].select { limits[it].to_i.positive? }
    phrase = kinds.map { t("stored_files.editor.kinds.#{it}") }.to_sentence(**t("stored_files.editor.kinds_sentence"))
    refusal = kinds.any? ? t("stored_files.editor.type_not_allowed", name: "%{name}", phrase:) : t("stored_files.editor.type_not_allowed_none", name: "%{name}")
    storage_full = t("stored_files.editor.storage_full", name: "%{name}")
    t("stored_files.editor").merge(type_not_allowed: refusal, storage_full:)
  end
end
