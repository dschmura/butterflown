class MemoryResource < ApplicationRecord
  # A reflection whose original was deleted or withdrawn, kept by its writer as a memory of their own: their
  # words and the photos they added, nothing of the original author's. See /docs/developer/memories.
  module Keeping
    extend ActiveSupport::Concern

    class NotKeepable < StandardError; end

    included do
      belongs_to :kept_as_memory, class_name: "Memory", optional: true
    end

    # Out of their sight because its author deleted it or took it back, not because a block or a removal
    # for cause hides it; while they still see the reflection, may post memories there, and only once.
    def keepable_by?(user)
      reflection? && user.present? && contributor_id == user.id && not_kept_yet? && hidden_at.nil? &&
        may_post_there?(user) && MemoryResource.visible_to(user).exists?(id) &&
        (memory.discarded? || withdrawn_by_its_author_from?(user))
    end

    # Returns the new memory; the reflection stays with the original until that is gone.
    def keep_as_memory!(visibility: "only_me")
      transaction do
        lock!
        raise NotKeepable unless keepable_by?(contributor)

        memory.workspace.post_memory(author: contributor, resources: [ written_part, *photo_parts ], visibility: visibility).tap do |kept|
          kept.save! unless kept.persisted?
          update!(kept_as_memory: kept)
        end
      end
    end

    private

    # A kept memory its writer deleted, as the app deletes or for good, offers it again.
    def not_kept_yet? = kept_as_memory.nil? || kept_as_memory.discarded?

    def may_post_there?(user)
      return false unless memory.workspace.accepts_new_memories?

      memory.workspace.memberships.kept.find_by(user: user)&.may_post_memories? == true
    end

    def withdrawn_by_its_author_from?(user)
      original_withdrawn_for?(user) && !blocked_by_the_author?(user) && !author_removed_for_cause?
    end

    def blocked_by_the_author?(user)
      Block.where(blocker_id: memory.author_id, blocked: user)
        .merge(Block.where(workspace_id: memory.workspace_id).or(Block.where(everywhere: true))).exists?
    end

    def author_removed_for_cause?
      memory.workspace.memberships.exists?(user_id: memory.author_id, departure: "removed_for_cause")
    end

    def written_part = { kind: "written_reflection", body: body }

    # Their own photos on the original, out of moderation's reach, re-uploaded so each is cleaned like any new one.
    def photo_parts
      memory.resources.where(contributor_id: contributor_id, kind: "photo", hidden_at: nil).filter_map do |photo|
        next unless photo.photo.attached?

        { kind: "photo", alt_text: photo.alt_text, taken_on: photo.taken_on, place: photo.place, share_details: photo.share_details,
          photo: { io: StringIO.new(photo.photo.download), filename: photo.photo.filename.to_s, content_type: photo.photo.content_type } }
      end
    end
  end
end
