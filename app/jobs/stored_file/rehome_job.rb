class StoredFile::RehomeJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 100
  # Long enough for the stored_files worker to clean a pass's files, well inside StoredFile::STUCK_AFTER, when one is failed as stuck.
  PASS_WAIT = 5.minutes

  def perform(cursor = nil, pass_waiting = false)
    batch = StoredFile.legacy_bodies.where(id: (cursor.to_i + 1)..).order(:id).limit(BATCH_SIZE).pluck(:id, :record_id)
    pass_waiting = batch.map { |_body_id, document_id| rehome_document(document_id) }.any? || pass_waiting
    if batch.size == BATCH_SIZE then self.class.perform_later(batch.last.first, pass_waiting)
    elsif pass_waiting then self.class.set(wait: PASS_WAIT).perform_later
    end
  end

  private

  # Returns true while the pass must wait. The re-home and the rewrite commit in one transaction, whose immediate
  # SQLite lock keeps two runs from making two files. See /docs/developer/stored-files.
  def rehome_document(document_id)
    Document.transaction do
      document = Document.find(document_id)
      fragment = ActionText::Fragment.wrap(document.body.body.to_html)
      outcomes = fragment.find_all(ActionText::Attachment.tag_name).map { |node| rewrite(node, document) }
      document.update!(body: fragment.to_html) if outcomes.include?(:rewritten)
      outcomes.include?(:waiting)
    end
  rescue StandardError => error
    Rails.error.report(error, context: { document_id: })
    false
  end

  def rewrite(node, document)
    blob = StoredFile.legacy_blob(node) or return
    stored_file = StoredFile.rehome_blob!(blob, holder: document)
    return :waiting if stored_file.state.in?(%w[waiting processing])
    return unless stored_file.state == "ready"

    node["sgid"] = stored_file.attachable_sgid
    Document::NODE_ATTRIBUTES_STRIPPED.each { |name| node.remove_attribute(name) }
    :rewritten
  rescue StoredFile::Rehoming::NotRehomable
    nil
  end
end
