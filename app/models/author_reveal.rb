# An admin learning who wrote an anonymous memory, with a reason, only through an open flag or request
# about it routed to them; logged and shown to the other admins. See /docs/developer/moderation.
class AuthorReveal < ApplicationRecord
  include Tenanted
  include Moderation::Audited

  ITEM_TYPES = %w[Flag RemovalRequest].freeze

  # Optional: the reveal outlives the memory it revealed, and the item it went through.
  belongs_to :memory, optional: true
  belongs_to :moderation_item, polymorphic: true, optional: true
  belongs_to :revealed_by, class_name: "User"
  # Kept so the reveal is still routed by whose memory it was once the memory is gone.
  belongs_to :revealed_author, class_name: "User", optional: true

  encrypts :reason

  # Inside the save's transaction: the item is re-read under its lock, so one closed meanwhile is refused.
  before_validation :lock_the_item, :take_from_the_memory, on: :create

  validates :reason, presence: true
  validate :memory_is_anonymous, :revealed_by_an_admin_or_operator, :through_an_open_item_that_reaches_them, on: :create

  # Inside the save's transaction: a reveal whose audit row fails is no reveal.
  after_create :log_the_reveal

  def involved = [ revealed_author ]

  # The same, by id, for a page routing many items without loading who they are.
  def involved_ids(routing: nil) = [ revealed_author_id ]

  private

  def lock_the_item
    moderation_item.lock! if ITEM_TYPES.include?(moderation_item_type) && moderation_item&.persisted?
  end

  def take_from_the_memory
    return unless memory

    self.workspace = memory.workspace
    self.revealed_author = memory.author
    self.by_operator = !admin_here? && revealed_by&.operator?
  end

  def memory_is_anonymous
    errors.add(:memory, :not_anonymous) unless memory&.anonymous?
  end

  # by_operator is set only for a current operator; the item check below decides whether it fell to them.
  def revealed_by_an_admin_or_operator
    errors.add(:revealed_by, :not_an_admin) unless admin_here? || by_operator?
  end

  def admin_here? = workspace&.memberships&.kept&.find_by(user: revealed_by)&.admin? || false

  def through_an_open_item_that_reaches_them
    item = moderation_item if ITEM_TYPES.include?(moderation_item_type)
    # An only admin decides their own direct hide, but never reveals through it, or any item they raised.
    return errors.add(:moderation_item, :raised_it) if item && item.raised_by == revealed_by
    return if item&.open? && memory && item_about_the_memory?(item) && item.handled_by?(revealed_by)

    errors.add(:moderation_item, :no_open_item)
  end

  # About the memory itself or the author's own resource on it: an item about someone else's
  # perspective was never about the hidden author.
  def item_about_the_memory?(item)
    case item
    when Flag then item.flaggable == memory || authors_own_resource?(item.flaggable)
    when RemovalRequest then authors_own_resource?(item.memory_resource)
    end
  end

  def authors_own_resource?(resource)
    resource.is_a?(MemoryResource) && resource.memory_id == memory.id && !resource.perspective?
  end

  def log_the_reveal
    # An operator's reveal stays out of the community's log: telling its admins would tell a sole admin who wrote it.
    audit!("author_reveal.created", by: revealed_by, in_workspace: (workspace unless by_operator?),
      metadata: { "revealed_by" => revealed_by_id, "memory_id" => memory_id, "through" => "#{moderation_item_type} #{moderation_item_id}" })
  end
end
