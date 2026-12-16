# A lightweight acknowledgement under a memory or under someone's reflection on it. Seen only with its
# memory, so it hides when the memory is withdrawn and returns when it is shared again. See /docs/developer/comments.
class Comment < ApplicationRecord
  include SeenThrough
  include WrittenWords
  include Moderation::Reviewable
  COMMENTABLE_TYPES = %w[Memory MemoryResource].freeze

  belongs_to :memory
  belongs_to :commentable, polymorphic: true
  belongs_to :author, class_name: "User"

  # Nullified, not deleted: what was flagged stays on the admins' record.
  has_many :flags, as: :flaggable, dependent: :nullify

  MAX_LENGTH = 2000

  before_validation :take_the_memory

  validate :words_present, :words_hold_no_attachments, :words_short_enough
  validate :on_a_memory_or_reflection
  validate :memory_open_to_additions, on: :create

  NOT_HIDDEN = "comments.hidden_at IS NULL OR comments.author_id = :viewer".freeze

  # "B can't see A's discussion": a block in the memory's community, or everywhere, hides A's comments from B.
  NOT_BLOCKED_BY_AUTHOR = <<~SQL.squish
    NOT EXISTS (SELECT 1 FROM blocks JOIN memories ON memories.id = comments.memory_id
                WHERE blocks.blocker_id = comments.author_id AND blocks.blocked_id = :viewer
                  AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere))
  SQL

  # Hidden like their memories, unless credited anonymously, which would point at who wrote them.
  AUTHOR_NOT_REMOVED_FOR_CAUSE = <<~SQL.squish
    EXISTS (SELECT 1 FROM memories WHERE memories.id = comments.memory_id
              AND memories.anonymous AND memories.author_id = comments.author_id)
    OR NOT EXISTS (SELECT 1 FROM memberships JOIN memories ON memories.id = comments.memory_id
                   WHERE memberships.workspace_id = memories.workspace_id
                     AND memberships.user_id = comments.author_id
                     AND memberships.departure = 'removed_for_cause')
  SQL

  # counting_hidden_for_me: as for memories, for moderation steps a personal hide must never cost them.
  scope :visible_to, ->(user, counting_hidden_for_me: false) {
    next none if user.nil?

    resources = MemoryResource.visible_to(user, counting_hidden_for_me: counting_hidden_for_me).select(:id)
    on_what_they_see = Comment.where(commentable_type: "Memory")
      .or(Comment.where(commentable_type: "MemoryResource", commentable_id: resources))

    where(memory_id: Memory.visible_to(user, counting_hidden_for_me: counting_hidden_for_me)).merge(on_what_they_see)
      .where(NOT_HIDDEN, viewer: user.id)
      .where(NOT_BLOCKED_BY_AUTHOR, viewer: user.id)
      .where(AUTHOR_NOT_REMOVED_FOR_CAUSE)
  }

  # Shown, but collapsed, for someone who blocked its writer. Never for an anonymous memory's own author,
  # whose comment collapsing for the person who blocked them would say who wrote it.
  def collapsed_for?(viewer)
    return false if credit.anonymous?

    viewer.present? && Block.where(blocker: viewer, blocked_id: author_id)
      .merge(Block.where(workspace_id: memory.workspace_id).or(Block.where(everywhere: true))).exists?
  end

  # The anonymous memory's own author comments on it anonymously.
  def credit
    Memory::Credit.of(author, community: memory.workspace, anonymous: memory.anonymous? && author_id == memory.author_id)
  end

  # The memory it is under, taken from what it is on, never from an assigned memory_id.
  def target_memory = on_reflection? ? commentable.memory : (commentable if commentable.is_a?(Memory))

  def on_reflection? = commentable.is_a?(MemoryResource)

  def hide! = update!(hidden_at: hidden_at || Time.current)

  def bring_back!
    update!(hidden_at: nil) unless Flag.hiding_comment(self).exists?
  end

  def hidden? = hidden_at.present?

  # Its plain words, wherever a comment is excerpted or compared.
  def body = plain_words

  # The seeds and older callers hand a new comment plain text, which becomes its words.
  def body=(plain)
    self.words = WrittenWords.from_plain(plain.to_s)
  end

  private

  def words_writer_id = author_id

  # Counted on the words, not their formatting.
  def words_short_enough
    errors.add(:words, :too_long, count: MAX_LENGTH) if body.length > MAX_LENGTH
  end

  def take_the_memory
    self.memory = commentable.is_a?(Memory) ? commentable : commentable.memory if COMMENTABLE_TYPES.include?(commentable_type) && commentable
  end

  # While moderation has the whole memory hidden, nothing is added under it.
  def memory_open_to_additions
    errors.add(:memory, :hidden_by_moderation) if target_memory&.persisted? && Flag.holding(target_memory).exists?
  end

  def on_a_memory_or_reflection
    return if commentable.is_a?(Memory) || (commentable.is_a?(MemoryResource) && commentable.reflection?)

    errors.add(:commentable, :not_commentable)
  end
end
