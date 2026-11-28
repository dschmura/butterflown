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

  before_validation :take_from_the_memory, on: :create

  validates :reason, presence: true
  validate :memory_is_anonymous, :revealed_by_an_admin_here, :through_an_open_item_that_reaches_them, on: :create

  # Inside the save's transaction: a reveal whose audit row fails is no reveal.
  after_create :log_the_reveal

  def involved = [ revealed_author ]

  private

  def take_from_the_memory
    return unless memory

    self.workspace = memory.workspace
    self.revealed_author = memory.author
  end

  def memory_is_anonymous
    errors.add(:memory, :not_anonymous) unless memory&.anonymous?
  end

  def revealed_by_an_admin_here
    errors.add(:revealed_by, :not_an_admin) unless workspace&.memberships&.kept&.find_by(user: revealed_by)&.admin?
  end

  def through_an_open_item_that_reaches_them
    item = moderation_item if ITEM_TYPES.include?(moderation_item_type)
    return if item&.open? && memory && item_about_the_memory?(item) && item.handled_by?(revealed_by)

    errors.add(:moderation_item, :no_open_item)
  end

  def item_about_the_memory?(item)
    case item
    when Flag then item.flagged_memory == memory
    when RemovalRequest then item.memory_resource&.memory_id == memory.id
    end
  end

  def log_the_reveal
    audit!("author_reveal.created", by: revealed_by,
      metadata: { "revealed_by" => revealed_by_id, "memory_id" => memory_id, "through" => "#{moderation_item_type} #{moderation_item_id}" })
  end
end
