class StoredFile < ApplicationRecord
  # A stored file taken up by its holder: claimed, released or copied. See /docs/developer/stored-files.
  module Holding
    extend ActiveSupport::Concern

    class NotClaimable < StandardError; end
    class NotCopyable < StandardError; end

    # One guarded write, so two saves can never both claim it; the job is enqueued once the surrounding transaction commits.
    def claim!(holder:)
      claimed = StoredFile.where(id:, holder_id: nil, state: "waiting")
                          .update_all(holder_type: holder.class.polymorphic_name, holder_id: holder.id, state: "processing", updated_at: Time.current)
      raise NotClaimable, "stored file #{id} is held or not waiting" if claimed.zero?

      reload
      ProcessJob.perform_later(self, revision)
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

    # For another holder in this file's own workspace, from its original, which the job seals again under the copy's id.
    # Nothing is shown: the source owner chose that for the source's readers.
    def copy_for(holder:, workspace:)
      raise NotCopyable, "stored file #{id} is not ready with an original" unless state == "ready" && original.attached?
      raise NotCopyable, "stored file #{id} is another workspace's" unless workspace && workspace_id == workspace.id

      bytes = opened_original
      StoredFile.transaction do
        copy = StoredFile.create!(uploader:, workspace:, holder:, kind:, state: "processing", details:, edits:, description:, original_content_type:,
                           upload: { io: StringIO.new(bytes), filename: "upload", content_type: original_content_type })
        ProcessJob.perform_later(copy, copy.revision)
        copy
      end
    end

    private

    def opened_original
      Original.decrypt(original.download, stored_file_id: id)
    rescue Original::Unreadable
      raise NotCopyable, "stored file #{id} has an original that does not open"
    end
  end
end
