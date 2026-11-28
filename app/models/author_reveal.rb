# An admin learning who wrote an anonymous memory, with a reason. Every reveal is logged where
# only admins read it. See /docs/developer/moderation.
class AuthorReveal < ApplicationRecord
  include Tenanted
  include Moderation::Audited

  # Optional: the reveal outlives the memory it revealed.
  belongs_to :memory, optional: true
  belongs_to :revealed_by, class_name: "User"

  encrypts :reason

  before_validation :take_from_the_memory, on: :create

  validates :reason, presence: true
  validate :memory_is_anonymous, :revealed_by_an_admin_here, on: :create

  # Inside the save's transaction: a reveal whose audit row fails is no reveal.
  after_create :log_the_reveal

  def involved = [ memory&.author ]

  private

  def take_from_the_memory
    self.workspace = memory.workspace if memory
  end

  def memory_is_anonymous
    errors.add(:memory, :not_anonymous) unless memory&.anonymous?
  end

  def revealed_by_an_admin_here
    errors.add(:revealed_by, :not_an_admin) unless workspace&.memberships&.kept&.find_by(user: revealed_by)&.admin?
  end

  def log_the_reveal
    audit!("author_reveal.created", by: revealed_by, metadata: { "revealed_by" => revealed_by_id, "memory_id" => memory_id })
  end
end
