class MemoryResource < ApplicationRecord
  # A reflection whose original was deleted or withdrawn, kept by its writer as a memory of their own: their
  # words and the photos and files they added, nothing of the original author's. See /docs/developer/memories.
  module Keeping
    extend ActiveSupport::Concern

    class NotKeepable < StandardError; end
    # One of its files is still being prepared, so it can't be copied yet.
    class FilesNotReady < NotKeepable; end

    included do
      belongs_to :kept_as_memory, class_name: "Memory", optional: true
    end

    # Once the original is out of their sight, whatever the reason, so the offer never says why; never while
    # it is in sight; not while moderation holds it. While they see the reflection, may post there, and once.
    def keepable_by?(user)
      reflection? && user.present? && contributor_id == user.id && not_kept_yet? && hidden_at.nil? &&
        may_post_there?(user) && MemoryResource.visible_to(user).exists?(id) && !held_by_moderation? &&
        original_out_of_sight_for?(user)
    end

    # Returns the new memory; the reflection stays with the original until that is gone.
    def keep_as_memory!(visibility: "only_me")
      transaction do
        lock!
        raise NotKeepable unless keepable_by?(contributor)

        memory.workspace.post_memory(author: contributor, resources: [ written_part, *photo_parts, *file_parts ], visibility: visibility).tap do |kept|
          kept.save! unless kept.persisted?
          update!(kept_as_memory: kept)
          follow_the_original(kept)
        end
      end
    end

    protected

    # A ready file is copied as the new words are saved. One that failed has nothing to bring, so it stays behind.
    def words_to_keep
      words_changing_files do |node, stored_file|
        if stored_file.nil? || stored_file.state == "failed" then node.remove
        elsif stored_file.state != "ready" then raise FilesNotReady, "stored file #{stored_file.id} is #{stored_file.state}"
        elsif stored_file.original_removed? then node["sgid"] = upload_of_cleaned(stored_file).attachable_sgid
        end
      end
    end

    private

    # The kept memory follows the original it came from. Linked directly, since the original is out of the writer's
    # sight by now; each end still shows only to a viewer who can see both.
    def follow_the_original(kept)
      MemoryLink.create!(downstream: kept, upstream: memory, workspace: memory.workspace)
    end

    # A kept memory its writer deleted, as the app deletes or for good, offers it again.
    def not_kept_yet? = kept_as_memory.nil? || kept_as_memory.discarded?

    def may_post_there?(user)
      return false unless memory.workspace.accepts_new_memories?

      memory.workspace.memberships.kept.find_by(user: user)&.may_post_memories? == true
    end

    # As their feed shows it: their own block of a named author hides it too, never an anonymous one, which
    # stays in sight so that blocking someone can't say who wrote it. A hide of their own isn't the original going.
    def original_out_of_sight_for?(user)
      !Memory.visible_to(user, counting_hidden_for_me: true).hiding_authors_blocked_by(user).exists?(memory_id)
    end

    # The author's own words on the original hidden by moderation, as a hide of the whole memory also does.
    def held_by_moderation? = memory.resources.where(contributor_id: memory.author_id).where.not(hidden_at: nil).exists?

    # What the words place goes by its key here until its copy is saved. See Words.name_new_parts!
    def written_part
      fragment = Nokogiri::HTML5.fragment(words_to_keep)
      markers_in(fragment).each { |marker| marker["sgid"] = "#{WrittenWords::NEW_PART}#{part_named(marker)}" }
      { kind: "written_reflection", words: fragment.to_html }
    end

    # The files beside their words, each copied as those in the words are.
    def file_parts
      MemoryResource.visible_to(contributor).kind_file.where(memory_id: memory_id, contributor_id: contributor_id, hidden_at: nil).order(:id)
        .filter_map { |file| file.words_to_keep.presence&.then { |words| { kind: "file", words: words, place_key: file.id, **file.slice(:taken_on, :place, :share_details) } } }
    end

    # A copy is made from the original, so one whose original is gone starts again from its cleaned file.
    def upload_of_cleaned(stored_file)
      stored_file.file.open do |cleaned|
        StoredFile.create_sealed!(cleaned, uploader: contributor, workspace: memory.workspace, kind: stored_file.kind, state: "waiting")
      end
    end

    # Their own photos on the original, out of moderation's reach: the same photos, used once more. One never framed
    # says it is whole, or it would start as it was last cropped elsewhere.
    def photo_parts
      memory.resources.where(contributor_id: contributor_id, kind: "photo", hidden_at: nil).includes(owned_photo: :image_attachment)
        .select(&:ready_to_serve?).map { |photo| { kind: "photo", photo_id: record_of(photo).id, framing: photo.framing || ::Photo::Framing::ALL_OF_IT, share_details: photo.share_details, place_key: photo.id } }
    end

    # One added while the app was being updated has none yet; saving it makes one.
    def record_of(photo)
      photo.save!(validate: false) if photo.photo_id.nil?
      photo.owned_photo
    end
  end
end
