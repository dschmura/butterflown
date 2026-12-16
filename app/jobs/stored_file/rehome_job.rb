class StoredFile::RehomeJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 100
  # Long enough for the stored_files worker to clean a pass's files, well inside StoredFile::STUCK_AFTER, when one is failed as stuck.
  PASS_WAIT = 5.minutes

  # Named after the error it stands in for, whose own message or cause may quote an encrypted text.
  class Failed < StandardError
    def self.standing_in_for(error) = new(error.class.name).tap { |failed| failed.set_backtrace(error.backtrace) }
  end

  def perform(cursor = nil, pass_waiting = false)
    batch = StoredFile.legacy_bodies.where(id: (cursor.to_i + 1)..).order(:id).limit(BATCH_SIZE).pluck(:id, :record_type, :record_id)
    pass_waiting = batch.map { |_text_id, record_type, record_id| rehome_text(record_type, record_id) }.any? || pass_waiting
    if batch.size == BATCH_SIZE then self.class.perform_later(batch.last.first, pass_waiting)
    elsif pass_waiting then self.class.set(wait: PASS_WAIT).perform_later
    end
  end

  private

  # Returns true while the pass must wait. The read, the re-home and the rewrite share one transaction, whose immediate
  # SQLite lock keeps out a second run and anyone's save. See /docs/developer/stored-files.
  def rehome_text(record_type, record_id)
    holder, outcomes = ActionText::RichText.transaction do
      holder = record_type.constantize.unscoped.find_by(id: record_id)
      [ holder, holder ? rewrite_text(holder) : [] ]
    end
    refresh_page(holder) if outcomes.include?(:rewritten)
    outcomes.include?(:waiting)
  rescue StandardError => error
    Rails.error.report(Failed.standing_in_for(error), context: { record_type:, record_id: })
    false
  end

  # Saves the text alone: its holder is not validated, called back or marked as edited.
  def rewrite_text(holder)
    rich_text = holder.public_send(:"rich_text_#{holder.rich_text_with_files}")
    body = rich_text&.body or return []

    fragment = ActionText::Fragment.wrap(body.to_html)
    outcomes = fragment.find_all(ActionText::Attachment.tag_name).map { |node| rewrite(node, holder) }
    holder.class.no_touching { rich_text.update!(body: fragment.to_html) } if outcomes.include?(:rewritten)
    outcomes
  end

  def rewrite(node, holder)
    blob = StoredFile.legacy_blob(node) or return
    stored_file = StoredFile.rehome_blob!(blob, holder:)
    return :waiting if stored_file.state.in?(%w[waiting processing])
    return unless stored_file.state == "ready"

    node["sgid"] = stored_file.attachable_sgid
    WritesRichTextFiles::NODE_ATTRIBUTES_STRIPPED.each { |name| node.remove_attribute(name) }
    :rewritten
  rescue StoredFile::Rehoming::NotRehomable
    nil
  end

  # An open page still draws the old blob, which is purged now. A failed refresh never undoes the rewrite.
  def refresh_page(holder)
    Turbo::StreamsChannel.broadcast_refresh_to(holder)
  rescue StandardError => error
    Rails.logger.error("Broadcast failed for #{holder.class.name} #{holder.id}: #{error.class}")
  end
end
