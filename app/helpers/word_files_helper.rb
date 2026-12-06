module WordFilesHelper
  # A file uploaded for a memory's words goes out through its community's route alone; any other blob keeps the
  # stock one. See /docs/developer/memories.
  def word_file_path_for(blob)
    return if blob.metadata[WrittenWords::UPLOADED_BY].blank?

    workspace = Current.workspace || workspace_holding(blob)
    workspace_word_file_path(workspace, blob.signed_id) if workspace
  end

  private

  def workspace_holding(blob)
    rich_texts = ActiveStorage::Attachment.where(blob_id: blob.id, record_type: "ActionText::RichText", name: "embeds").select(:record_id)
    words = ActionText::RichText.where(id: rich_texts)
    Workspace.joins(memories: :resources).find_by(memory_resources: { id: words.where(record_type: "MemoryResource").select(:record_id) }) ||
      Workspace.joins(memories: :comments).find_by(comments: { id: words.where(record_type: "Comment").select(:record_id) })
  end
end
