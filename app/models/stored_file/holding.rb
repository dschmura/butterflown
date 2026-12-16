class StoredFile < ApplicationRecord
  # A stored file taken up by its holder: claimed, released or copied. See /docs/developer/stored-files.
  module Holding
    extend ActiveSupport::Concern

    class NotClaimable < StandardError; end
    class NotCopyable < StandardError; end
    class OriginalRemoved < NotCopyable; end

    # A caption or poster has its recording's holder, so its recording's holder answers for it.
    included do
      belongs_to :parent, class_name: "StoredFile", optional: true, inverse_of: :children
      has_many :children, class_name: "StoredFile", foreign_key: :parent_id, inverse_of: :parent, dependent: :destroy

      before_validation { self.holder ||= parent.holder if parent }
      validate { errors.add(:holder, :invalid) if parent && holder != parent.holder }
      validate { errors.add(:parent, :invalid) if parent && (parent.parent_id || parent_id == id || children.exists?) }
    end

    # One guarded write, so two saves can never both claim it; the job is enqueued once the surrounding transaction commits.
    # A child or a slotted file is never claimed: a claim would skip the parent's holder and the slot's kinds.
    def claim!(holder:)
      refuse_claim_over_cap!
      claimed = StoredFile.where(id:, holder_id: nil, state: "waiting", parent_id: nil, slot: nil)
                          .update_all(holder_type: holder.class.polymorphic_name, holder_id: holder.id, state: "processing", updated_at: Time.current)
      raise NotClaimable, "stored file #{id} is held or not waiting" if claimed.zero?

      reload
      ProcessJob.perform_later(self, revision)
    end

    # A waiting upload stops counting after an hour, so claiming is where a user's files in the queue are counted again.
    def refuse_claim_over_cap!
      return unless kind.in?(WAITING_LIMITS) && StoredFile.waiting_full?(uploader, kind, claiming: true)

      errors.add(:base, :"#{kind}s_waiting", message: StoredFile.waiting_sentence(kind))
      raise ActiveRecord::RecordInvalid, self
    end

    # For the sweep: destroyed only if it is still waiting and unheld when the transaction takes it, so a claim that lands first wins.
    def sweep_unclaimed
      transaction do
        next false unless StoredFile.exists?(id:, holder_id: nil, state: "waiting")

        destroy!
        true
      end
    end

    # Nothing holds it any more. Active Storage purges the blobs later, in its own jobs.
    def release! = destroy!

    # Keeps the cleaned file. One still being prepared needs its bytes until it is ready or refused, and drops them then.
    # A caller decides who may, as for `release!`.
    def remove_original!
      with_lock do
        [ self, *children ].each { |stored_file| stored_file.remove_own_original! }
      end
      self
    end

    def original_removed? = original_removed_at.present?

    # For a file whose bytes storage refused, or whose job the queue did, after its row committed. Never raises, so its caller can still raise why.
    def release_unstored
      release! if persisted?
    rescue StandardError => error
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.release_unstored")
    end

    # For another holder in this file's own workspace; the job reads this file's original and seals it again under the copy's id.
    # No detail is shown: the source owner chose that for the source's readers. `by`, the writer, is who the video cap counts.
    def copy_for(holder:, workspace:, by:)
      raise OriginalRemoved, "stored file #{id} had its original removed" if original_removed?
      # Not original.attached?, which loads the blob through Attachment's delegate_missing_to.
      raise NotCopyable, "stored file #{id} is not ready with an original" unless state == "ready" && original_attachment
      raise NotCopyable, "stored file #{id} is another workspace's" unless workspace && workspace_id == workspace.id
      raise ArgumentError, "a #{kind} copy names the writer the waiting cap counts it against (by:)" if kind.in?(WAITING_LIMITS) && by.nil?

      StoredFile.transaction do
        copy = StoredFile.create!(uploader:, workspace:, holder:, kind:, state: "processing", details: details&.except("requeued_revision"), edits: edits.except("frame_queued_at"), description:, original_content_type:, copied_from: self,
                                  copied_by: by)
        ProcessJob.perform_later(copy, copy.revision)
        copy_words_to(copy) if recording?
        copy
      end
    end

    private

    # Its transcript and ready captions, which a reader who can't hear it needs wherever it is.
    def copy_words_to(copy)
      copy.update!(transcript: transcript.body.to_html) if transcript?
      captions.where(state: "ready").each do |caption|
        copied = StoredFile.create!(parent: copy, copied_from: caption, uploader:, workspace:, kind: "caption", state: "processing", label: caption.label, edits: caption.edits,
                                    original_content_type: caption.original_content_type)
        ProcessJob.perform_later(copied, copied.revision)
      end
    end

    protected

    # Marked once, but emptied every time: bytes can be sealed, or kept by an older version, after the mark.
    def remove_own_original!
      update_columns(original_removed_at: Time.current) unless original_removed?
      return unless state.in?(Processing::REPROCESSABLE_STATES)

      was = state
      drop_sealed_bytes!
      StoredFile.current_transaction.after_commit { refresh_holder } if state != was
    end

    # With any seal the caller made and never attached. UnattachedBlobsSweepJob purges what a crash after the commit leaves.
    def drop_sealed_bytes!(unattached = nil)
      dropped = [ upload, original ].select(&:attached?).map { |held| held.blob.tap { held.detach } }
      update_columns(original_content_type: nil, original_key_fingerprint: nil)
      # With nothing left to clean from, readers keep the earlier cleaned file.
      update_columns(state: "ready", failure: nil) if state == "failed" && file.attached?
      StoredFile.current_transaction.after_commit { [ *dropped, *unattached ].each(&:purge_later) }
    end
  end
end
