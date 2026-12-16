# A member asking the admins to look at a memory, one of its resources, or a comment. Unlike a removal request,
# the flagger keeps seeing it. See /docs/developer/moderation.
class Flag < ApplicationRecord
  include Tenanted
  include Moderation::Handled

  OUTCOMES = %w[removed changed kept].freeze
  FLAGGABLE_TYPES = %w[Memory MemoryResource Comment].freeze

  # Optional: a flag outlives what it flagged, keeping whose it was and whether anonymously.
  belongs_to :flaggable, polymorphic: true, optional: true
  belongs_to :flagger, class_name: "User"
  belongs_to :flagged_author, class_name: "User", optional: true
  # An anonymous memory's author, part of every flag about it, someone else's perspective included.
  belongs_to :hidden_author, class_name: "User", optional: true

  encrypts :reason

  enum :outcome, OUTCOMES.index_by(&:itself), prefix: true, validate: { allow_nil: true }

  before_validation :take_from_the_flagged, on: :create

  validates :reason, presence: true
  validates :flagger_id, uniqueness: { scope: [ :flaggable_type, :flaggable_id ] }, on: :create
  validate :flagger_sees_it, :not_their_own, on: :create

  # Open flags, or ones answered removed, that hid this resource or its whole memory. A memory's hide covered
  # only the resources it had then, so one added later isn't held back by it.
  scope :hiding, ->(resource) {
    where(flaggable_type: "MemoryResource", flaggable_id: resource.id)
      .or(where(flaggable_type: "Memory", flaggable_id: resource.memory_id, hid_at: resource.created_at..))
      .where.not(hid_at: nil)
      .where("flags.resolved_at IS NULL OR flags.outcome = 'removed'")
  }

  # Open flags, or ones answered removed, that hid this comment.
  scope :hiding_comment, ->(comment) {
    where(flaggable: comment).where.not(hid_at: nil).where("flags.resolved_at IS NULL OR flags.outcome = 'removed'")
  }

  # Hides of the whole memory that still stand: open, or answered removed. Nothing is added to it meanwhile.
  scope :holding, ->(memory) {
    where(flaggable: memory).where.not(hid_at: nil).where("flags.resolved_at IS NULL OR flags.outcome = 'removed'")
  }

  # A community's only admin decides their own direct hide, so it isn't about them; still about whoever it hid.
  def involved = [ (flagger unless decided_by_its_only_admin?), flagged_author, hidden_author ]

  # The same, by id, for a page routing many items without loading who they are.
  def involved_ids(routing: nil) = [ (flagger_id unless decided_by_its_only_admin?(routing: routing)), flagged_author_id, hidden_author_id ]

  # An only admin's own direct hide, theirs to decide (never a reflection on their own anonymous memory). A page
  # routing many flags passes its Routing, which has the admins already; an act reads them afresh.
  def decided_by_its_only_admin?(routing: nil)
    return false unless hidden_directly? && hidden_author_id != flagger_id

    admin_ids = routing ? routing.admin_ids : workspace.memberships.kept.includes(:role).select(&:admin?).map(&:user_id)
    admin_ids == [ flagger_id ]
  end

  def raised_by = flagger

  def about?(user) = flagged_author_id == user.id

  # What an admin comes across themselves: hidden at once, and flagged in their name so another
  # admin decides, or they do when they are its only admin. FlagPolicy#hide_directly? decides who may.
  def self.hide_directly!(flaggable, by:, reason:)
    transaction do
      create!(flaggable: flaggable, flagger: by, reason: reason, hidden_directly: true).tap { |flag| flag.hide_now!(by: by) }
    end
  end

  # Checked before the type is trusted, so an unknown type never reaches constantize.
  def flaggable_known? = FLAGGABLE_TYPES.include?(flaggable_type) && flaggable.present?

  def flagged_memory = flaggable.is_a?(Memory) ? flaggable : flaggable&.memory

  # The anonymous memory whose author a reveal through this flag may name: when it flags the memory or the
  # author's own part of it, as AuthorReveal checks again. Nil otherwise.
  def memory_to_reveal
    memory = flagged_memory
    return unless memory&.anonymous?

    memory if flaggable == memory || (flaggable.is_a?(MemoryResource) && !flaggable.perspective?)
  end

  def author_of_flagged
    case flaggable
    when Memory, Comment then flaggable.author
    when MemoryResource then flaggable.contributor
    end
  end

  # Re-checks under the lock who handles it, since an only admin's own direct hide moves when a second admin
  # arrives. The direct hide's own first hide, as it is filed, is its flagger's.
  def hide_now!(by:)
    transaction do
      lock!
      raise AlreadyResolved unless open?
      raise NotTheirsToHandle unless handled_by?(by) || (hidden_directly? && hid_at.nil? && by == flagger)

      update!(hid_at: hid_at || Time.current)
      flagged_items.each(&:hide!)
      audit!("flag.hidden", by: by, metadata: { "hidden_by" => by.id })
    end
  end

  # Removed takes it out of sight for good; changed or kept brings back what an urgent hide took,
  # unless something else still hides it.
  def resolve!(outcome, by:)
    close!(by: by, outcome: outcome) do
      if outcome_removed?
        update!(hid_at: hid_at || Time.current)
        flagged_items.each(&:hide!)
      else
        flagged_items.each(&:bring_back!)
      end
    end
  end

  # The flagged content purged: settled as removed, by nobody, since a deletion settles a flag.
  def settle_by_removal!
    transaction do
      lock!
      next unless open?

      update!(outcome: "removed", resolved_at: Time.current, resolved_by: nil)
      audit!("flag.resolved", by: nil, metadata: { "outcome" => "removed", "settled_by" => "purge" })
    end
  end

  private

  # What a hide takes out of sight: every resource of a flagged memory, or the one resource or comment flagged.
  def flagged_items
    return [] if flaggable.nil?

    flaggable.is_a?(Memory) ? flaggable.resources.to_a : [ flaggable ]
  end

  def take_from_the_flagged
    return unless flaggable_known?

    self.workspace = flagged_memory.workspace
    self.flagged_author = author_of_flagged
    self.hidden_author = flagged_memory.author if flagged_memory.anonymous?
    self.anonymous = flaggable.is_a?(Memory) ? flaggable.anonymous? : flaggable.credit.anonymous?
  end

  # One error whether it doesn't exist, isn't a memory or resource, or can't be seen.
  def flagger_sees_it
    return if flagger.nil?
    return if flaggable_known? && flaggable.class.visible_to(flagger, counting_hidden_for_me: true).exists?(flaggable_id)

    errors.add(:flaggable, :not_visible)
  end

  def not_their_own
    errors.add(:flaggable, :your_own) if flaggable_known? && flagger_id == flagged_author_id
  end
end
