class StoredFile < ApplicationRecord
  module Rehoming
    extend ActiveSupport::Concern

    class NotRehomable < StandardError; end

    # Failures a later pass may outlive: re-homing again retries such a file in place, keeping its id for any body naming it.
    RETRYABLE_FAILURES = %w[cleaner_unavailable stuck media_cell_off media_tool_missing].freeze
    MAX_REHOMING_RETRIES = 3
    # Short of a day, so a daily job finds them lapsed though its last retries came after it started.
    RETRIES_LAPSE_AFTER = 20.hours

    # A poster or cover comes from its recording, so it is re-homed if its recording is.
    def rehomed? = (parent || self).details.to_h.key?("rehomed_from_blob_id")

    def rehomed_from?(blob) = details.to_h["rehomed_from_blob_id"] == blob.id

    # Guarded on the failed revision, so two callers never both retry it, and on the removal of its original, which the old
    # blob would bring back. A retry that can't be sealed leaves the file failed.
    def retry_rehoming(blob)
      return false if kind.in?(Processing::RECORDING_KINDS) && !MediaTools.available?

      retries = retries_in_force
      return false unless rehoming_retryable? && retries < MAX_REHOMING_RETRIES

      transaction(requires_new: true) do
        moved = StoredFile.where(id:, state: "failed", revision:, original_removed_at: nil)
                          .update_all(state: "processing", failure: nil, revision: revision + 1, processing_started_at: nil, updated_at: Time.current)
        next false if moved.zero?

        reload.update!(details: details.merge("rehoming_retries" => retries + 1, "rehoming_retried_at" => Time.current.iso8601))
        StoredFile.with_plain_copy(blob) { seal_upload!(it) } unless original_stored?
        ProcessJob.perform_later(self, revision)
        true
      end
    end

    # A lost key is no transient failure, but the old blob still has the bytes the kept upload can't give.
    def rehoming_retryable? = failure.in?(RETRYABLE_FAILURES) || upload_key_missing?

    # The retries spent, until the last one is RETRIES_LAPSE_AFTER old; retries with no time recorded (from before it was kept) have lapsed.
    def retries_in_force
      retried_at = Time.iso8601(details.to_h["rehoming_retried_at"].to_s)
      retried_at > RETRIES_LAPSE_AFTER.ago ? details.to_h["rehoming_retries"].to_i : 0
    rescue ArgumentError
      0
    end

    class_methods do
      # Never held whole in memory, and deleted once the block has sealed it.
      def with_plain_copy(blob)
        Tempfile.create("rehomed", binmode: true) do |file|
          blob.download { |chunk| file.write(chunk) }
          yield file
        end
      end

      # Finds the holder's earlier file from this blob before making one. Its caller's transaction holds SQLite's immediate
      # lock, so two callers never both make one.
      def rehome_blob!(blob, holder:)
        raise NotRehomable, "#{holder.class.name} does not write rich text files, so nothing is re-homed onto it" unless holder.is_a?(WritesRichTextFiles)
        raise NotRehomable, "blob #{blob.id} is #{blob.content_type}, no type a document upload takes" unless kind_for(blob.content_type)

        rehomed_from(blob, holder) || create_rehomed(blob, holder)
      end

      def legacy_blob(node)
        named = attachable_named(node["sgid"])
        return named if named.is_a?(ActiveStorage::Blob)

        blob_addressed(node["url"]) unless named
      end

      def legacy_bodies
        embedding = ActiveStorage::Attachment.joins(:blob).where(record_type: ActionText::RichText.polymorphic_name, name: "embeds")
                                             .where(active_storage_blobs: { content_type: UPLOAD_CONTENT_TYPES })
        texts = ActionText::RichText.where(id: embedding.select(:record_id))
        writers = texts.distinct.pluck(:record_type).flat_map { |record_type| writers_stored_as(record_type) }
        writers.map { |writer| written_texts(writer.unscoped) }.reduce(ActionText::RichText.none, :or).merge(texts)
      end

      def legacy_rows_remaining = legacy_bodies.count

      private

      # A subclass's rows carry its base class's name, and a fork may rename or drop the class a row names.
      def writers_stored_as(record_type)
        model = record_type.safe_constantize
        return [] unless model.is_a?(Class) && model < ActiveRecord::Base

        [ model, *model.descendants ].select do |writer|
          writer.include?(WritesRichTextFiles) && writer.table_exists? && writer.reflect_on_association(:"rich_text_#{writer.rich_text_with_files}")
        end
      end

      def attachable_named(sgid)
        GlobalID::Locator.locate_signed(sgid, for: ActionText::Attachable::LOCATOR_NAME) if sgid.present?
      rescue ActiveRecord::RecordNotFound
        nil
      end

      # Whichever Active Storage route the address reaches once a browser resolves it, so no spelling of it is a remote image.
      def blob_addressed(url)
        route = Rails.application.routes.recognize_path(browser_path(url.to_s))
        signed_id = route[:signed_id] || route[:signed_blob_id]
        ActiveStorage::Blob.find_signed(signed_id) if signed_id
      rescue ActionController::RoutingError
        nil
      end

      # Mirrors the WHATWG URL parser's path steps; see /docs/developer/stored-files.
      def browser_path(url)
        url = url.sub(/\A[\x00-\x20]+/, "").delete("\t\n\r").tr("\\", "/").gsub(/[^!-~]|["<>`{}|^\[\]]/) { |character| ERB::Util.url_encode(character) }
        path = url.split(/[?#]/, 2).first.to_s.sub(%r{\A[a-z][a-z\d+.-]*:}i, "").sub(%r{\A/{2,}[^/]*}, "")
        path.split("/", -1).each_with_object([]) do |segment, kept|
          case segment.gsub(/%2e/i, ".")
          when "." then next
          when ".." then kept.pop
          else kept << segment
          end
        end.join("/").prepend("/")
      end

      def rehomed_from(blob, holder)
        where(holder:).find { |held| held.rehomed_from?(blob) }&.tap { |stored_file| stored_file.retry_rehoming(blob) }
      end

      def create_rehomed(blob, holder)
        workspace = holder.rehoming_workspace or raise NotRehomable, "#{holder.class.name} #{holder.id} has no workspace"
        raise NotRehomable, "blob #{blob.id} is not embedded in the saved text of #{holder.class.name} #{holder.id}, or is attached outside its neighbours' written text" unless embedded_here?(blob, holder, workspace)
        raise NotRehomable, "blob #{blob.id} is over its file type's size, or the type is off" unless within_limits?(blob, workspace)
        raise NotRehomable, "blob #{blob.id} is a recording and the media tools are unavailable" if kind_for(blob.content_type).in?(Processing::RECORDING_KINDS) && !MediaTools.available?

        stored_file = with_plain_copy(blob) do |plain|
          transaction(requires_new: true) do
            made = create!(workspace:, holder:, kind: kind_for(blob.content_type), state: "processing",
                           details: { "filename" => blob.filename.to_s, "rehomed_from_blob_id" => blob.id })
            # Named after the insert, where the waiting cap counts: a person's older files are never refused by it.
            made.update!(uploader: rehomed_uploader(blob, holder))
            made.seal_upload!(plain) { made.release_unstored }
          end
        end
        ProcessJob.perform_later(stored_file, stored_file.revision)
        stored_file
      end

      # Read from the blob's row before a byte is: a type the workspace or the app turned off, or a blob over its size, stays a blob.
      def within_limits?(blob, workspace)
        limit = workspace.file_limit(file_type_for(blob.content_type), :size)
        limit && blob.byte_size <= limit
      end

      # Someone deleted since, or never saved, is nobody: naming them would fail the save, or create them.
      def rehomed_uploader(blob, holder)
        uploader = holder.rehomed_uploader(blob)
        uploader if uploader && User.exists?(id: uploader.id)
      end

      # A posted sgid can name any blob: the holder's saved text must embed it, and nothing but its neighbours' written text
      # may attach it as well. A copy anywhere else fails closed, since no surviving row says which workspace uploaded it.
      def embedded_here?(blob, holder, workspace)
        attachments = ActiveStorage::Attachment.where(blob_id: blob.id)
        own = written_texts(holder.class.unscoped.where(id: holder.id))
        shared = holder.rehoming_neighbours(workspace).select { |records| records.klass.include?(WritesRichTextFiles) }.map { |records| written_texts(records) }
        attachments.exists?(embeds_of(own)) && attachments.where.not(embeds_of(shared.reduce(own, :or))).none?
      end

      def embeds_of(rich_texts) = { record_type: ActionText::RichText.polymorphic_name, name: "embeds", record_id: rich_texts.select(:id) }

      def written_texts(records)
        ActionText::RichText.where(record_type: records.klass.polymorphic_name, name: records.klass.rich_text_with_files, record_id: records.reselect(:id))
      end
    end
  end
end
