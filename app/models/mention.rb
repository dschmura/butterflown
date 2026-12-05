# A person or typed name on one resource; it only decides whether a name shows. Never Trackable: the
# feed would announce mentions on private memories. See /docs/developer/mentions.
class Mention < ApplicationRecord
  STATES = %w[pending approved unnamed].freeze
  ANSWER_WITHIN = 14.days
  TYPED_NAME_LIMIT = 100

  belongs_to :memory_resource
  belongs_to :mentioned_user, class_name: "User", optional: true
  belongs_to :mentioned_by, class_name: "User"

  has_one :memory, through: :memory_resource

  encrypts :typed_name

  enum :state, STATES.index_by(&:itself), validate: true

  validates :mentioned_user_id, uniqueness: { scope: :memory_resource_id }, allow_nil: true
  validates :typed_name, length: { maximum: TYPED_NAME_LIMIT }
  validate :person_or_name
  validate :memory_not_anonymous
  validate :mentioned_user_is_a_member
  validate :no_block_between_them, on: :create

  # Through the resource, so a mention on one moderation hid or the viewer hid for themselves stays out of sight.
  scope :visible_to, ->(user) { where(memory_resource_id: MemoryResource.visible_to(user)) }

  # Every mention of them they can answer, counting what they hid (it must not lapse unseen), never in a community
  # they're still joining nor by someone with a block between them. See /docs/developer/mentions.
  scope :of, ->(user) {
    joined = Memory.where(workspace_id: user.memberships.kept.where(joining_step: nil).select(:workspace_id))
    where(mentioned_user: user, memory_resource_id: MemoryResource.visible_to(user, counting_hidden_for_me: true).where(memory_id: joined))
      .where.not(id: by_someone_blocked_either_way)
  }

  # Mentions whose maker and mentioned person have a block between them, in the memory's community or everywhere.
  scope :by_someone_blocked_either_way, -> {
    joins(memory_resource: :memory).where(<<~SQL.squish).select(:id)
      EXISTS (SELECT 1 FROM blocks
              WHERE ((blocks.blocker_id = mentions.mentioned_user_id AND blocks.blocked_id = mentions.mentioned_by_id)
                  OR (blocks.blocker_id = mentions.mentioned_by_id AND blocks.blocked_id = mentions.mentioned_user_id))
                AND (blocks.workspace_id = memories.workspace_id OR blocks.everywhere))
    SQL
  }

  scope :awaiting_answer_from, ->(user) { of(user).pending }

  # A block one way, in this community or everywhere.
  def self.blocked?(blocker:, blocked:, community:)
    Block.where(blocker: blocker, blocked: blocked).where("blocks.workspace_id = ? OR blocks.everywhere", community.id).exists?
  end

  def self.lapse_overdue(now: Time.current)
    pending.where(expires_at: ..now).update_all(state: "unnamed", state_changed_at: now, updated_at: now)
  end

  def approve! = move_to("approved")
  def unname! = move_to("unnamed")
  def restore! = move_to("approved")

  # Unnamed under a block between the person mentioned and whoever mentioned them, or the memory's author:
  # a block keeps two people apart, however the mention got there.
  def name_shown?
    approved? && !blocked_between_them? && !blocked_between(mentioned_user_id, memory_resource.memory.author_id)
  end

  private

  def move_to(state)
    update!(state: state, state_changed_at: Time.current, expires_at: nil)
  end

  def person_or_name
    errors.add(:base, :person_or_name) unless mentioned_user.present? ^ typed_name.present?
  end

  def memory_not_anonymous
    errors.add(:base, :anonymous_memory) if memory_resource&.memory&.anonymous?
  end

  def mentioned_user_is_a_member
    return if mentioned_user.nil? || memory_resource.nil?
    errors.add(:mentioned_user, :not_mentionable) unless community.memberships.kept.exists?(user: mentioned_user)
  end

  # Someone they blocked can't be mentioned, with the same answer as for a non-member. A mention of someone who
  # blocked them saves unnamed instead (MemoryResource#mention), so it never tells its maker about a block.
  def no_block_between_them
    errors.add(:mentioned_user, :not_mentionable) if mentioned_user && Mention.blocked?(blocker: mentioned_by, blocked: mentioned_user, community: community)
  end

  def blocked_between_them? = blocked_between(mentioned_by_id, mentioned_user_id)

  def blocked_between(one, other)
    return false if one.nil? || other.nil?

    Block.where(blocker_id: [ one, other ], blocked_id: [ one, other ])
      .where("blocks.workspace_id = ? OR blocks.everywhere", community.id).exists?
  end

  def community
    memory_resource.memory.workspace
  end
end
