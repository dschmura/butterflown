# A member asking the admins to look at a memory or one of its resources. Unlike a removal request,
# the flagger keeps seeing it. See /docs/developer/moderation.
class Flag < ApplicationRecord
  include Tenanted
  include Moderation::Handled

  OUTCOMES = %w[acted dismissed].freeze
  FLAGGABLE_TYPES = %w[Memory MemoryResource].freeze

  # Optional: a flag outlives what it flagged, keeping whose it was and whether anonymously.
  belongs_to :flaggable, polymorphic: true, optional: true
  belongs_to :flagger, class_name: "User"
  belongs_to :flagged_author, class_name: "User", optional: true

  encrypts :reason

  enum :outcome, OUTCOMES.index_by(&:itself), prefix: true, validate: { allow_nil: true }

  before_validation :take_from_the_flagged, on: :create

  validates :reason, presence: true
  validates :flagger_id, uniqueness: { scope: [ :flaggable_type, :flaggable_id ] }, on: :create
  validate :flagger_sees_it, :not_their_own, on: :create

  # Open flags, or ones acted on, that hid this resource or its whole memory. A memory's hide covered
  # only the resources it had then, so one added later isn't held back by it.
  scope :hiding, ->(resource) {
    where(flaggable_type: "MemoryResource", flaggable_id: resource.id)
      .or(where(flaggable_type: "Memory", flaggable_id: resource.memory_id, hid_at: resource.created_at..))
      .where.not(hid_at: nil)
      .where("flags.resolved_at IS NULL OR flags.outcome = 'acted'")
  }

  def involved = [ flagger, flagged_author ]

  # Checked before the type is trusted, so an unknown type never reaches constantize.
  def flaggable_known? = FLAGGABLE_TYPES.include?(flaggable_type) && flaggable.present?

  def flagged_memory = flaggable.is_a?(Memory) ? flaggable : flaggable&.memory

  def author_of_flagged = flaggable.is_a?(Memory) ? flaggable.author : flaggable&.contributor

  def hide_now!(by:)
    transaction do
      lock!
      raise AlreadyResolved unless open?

      update!(hid_at: hid_at || Time.current)
      flagged_resources.each(&:hide!)
      audit!("flag.hidden", by: by, metadata: { "hidden_by" => by.id })
    end
  end

  # Dismissing brings back what an urgent hide took away, unless something else still hides it.
  def resolve!(outcome, by:)
    close!(by: by, outcome: outcome) do
      flagged_resources.each(&:bring_back!) if outcome_dismissed?
    end
  end

  private

  def flagged_resources
    return [] if flaggable.nil?

    flaggable.is_a?(Memory) ? flaggable.resources.to_a : [ flaggable ]
  end

  def take_from_the_flagged
    return unless flaggable_known?

    self.workspace = flagged_memory.workspace
    self.flagged_author = author_of_flagged
    self.anonymous = flaggable.is_a?(Memory) ? flaggable.anonymous? : flaggable.credit.anonymous?
  end

  # One error whether it doesn't exist, isn't a memory or resource, or can't be seen.
  def flagger_sees_it
    return if flagger.nil?
    return if flaggable_known? && flaggable.class.visible_to(flagger).exists?(flaggable_id)

    errors.add(:flaggable, :not_visible)
  end

  def not_their_own
    errors.add(:flaggable, :your_own) if flaggable_known? && flagger_id == flagged_author_id
  end
end
