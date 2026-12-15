class StoredFile < ApplicationRecord
  # A stored file taken up by its holder: claimed, released or copied. See /docs/developer/stored-files.
  module Holding
    extend ActiveSupport::Concern

    class NotClaimable < StandardError; end
    class NotCopyable < StandardError; end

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

    # For a file whose bytes storage refused after its row committed. Never raises, so its caller can still raise why.
    def release_unstored
      release! if persisted?
    rescue StandardError => error
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.release_unstored")
    end

    # For another holder in this file's own workspace; the job reads this file's original and seals it again under the copy's id.
    # Nothing is shown: the source owner chose that for the source's readers. `by`, the writer, is who the video cap counts.
    def copy_for(holder:, workspace:, by:)
      # Not original.attached?, which loads the blob through Attachment's delegate_missing_to.
      raise NotCopyable, "stored file #{id} is not ready with an original" unless state == "ready" && original_attachment
      raise NotCopyable, "stored file #{id} is another workspace's" unless workspace && workspace_id == workspace.id
      raise ArgumentError, "a #{kind} copy names the writer the waiting cap counts it against (by:)" if kind.in?(WAITING_LIMITS) && by.nil?

      StoredFile.transaction do
        copy = StoredFile.create!(uploader:, workspace:, holder:, kind:, state: "processing", details:, edits: edits.except("frame_queued_at"), description:, original_content_type:, copied_from: self,
                                  copied_by: by)
        ProcessJob.perform_later(copy, copy.revision)
        copy
      end
    end
  end
end
