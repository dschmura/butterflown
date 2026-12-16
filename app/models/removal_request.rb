# A member asking the author, or the admins, for a resource to be removed or changed. The requester
# hides it from themselves unless they untick that. See /docs/developer/moderation.
class RemovalRequest < ApplicationRecord
  include Tenanted
  include Moderation::Audited

  RECIPIENTS = %w[author admins].freeze
  OUTCOMES = %w[removed changed kept].freeze
  ANSWER_WITHIN = 3.days

  # What the author said before the admins had it, read by the admins as its history.
  AuthorHistory = Data.define(:asked_at, :answer, :answered_at, :note)

  class AlreadyDecided < StandardError; end
  class NotEscalatable < StandardError; end
  class NotTheirsToAnswer < StandardError; end

  # The form's "also hide it from me while this is decided", ticked unless they untick it.
  attribute :hide_from_me, :boolean, default: true

  # Optional so a missing resource fails as one they can't see, and so the request outlives its
  # resource, keeping whose it was and whether anonymously, like a flag.
  belongs_to :memory_resource, optional: true
  belongs_to :resource_author, class_name: "User", optional: true
  # An anonymous memory's author, part of every request about it, someone else's perspective included.
  belongs_to :hidden_author, class_name: "User", optional: true
  belongs_to :requester, class_name: "User"
  belongs_to :decided_by, class_name: "User", optional: true

  encrypts :reason, :author_note

  enum :recipients, RECIPIENTS.index_by(&:itself), prefix: :to, validate: true
  enum :outcome, OUTCOMES.index_by(&:itself), prefix: true, validate: { allow_nil: true }

  before_validation :take_from_the_resource, :send_anonymous_through_admins, :start_the_clock, on: :create

  validates :reason, presence: true
  validates :author_note, length: { maximum: 1000 }
  validates :requester_id, uniqueness: { scope: :memory_resource_id }, on: :create
  validate :requester_sees_it, :not_their_own, on: :create

  after_create :hide_it_from_the_requester

  scope :open, -> { where(decided_at: nil) }
  scope :overdue, ->(now: Time.current) { open.where(due_at: ..now) }
  scope :made_by, ->(user) { where(requester: user) }

  def open? = decided_at.nil?

  def answered_by_admins? = to_admins?

  # The author sees "removal requested" on either route; on an anonymous memory, only once an admin relays it.
  def reaches_author? = !anonymous? || relayed_at.present?

  def anonymous_author? = anonymous?

  def involved = [ requester, resource_author, hidden_author ]

  # The same, by id, for a page routing many items without loading who they are.
  def involved_ids(routing: nil) = [ requester_id, resource_author_id, hidden_author_id ]

  def raised_by = requester

  # Once the admins have it; until then it is the author's own to answer.
  def about?(user) = answered_by_admins? && resource_author_id == user.id

  # The anonymous memory whose author a reveal through this request may name: when it is about the author's own
  # part, as AuthorReveal checks again. Nil otherwise.
  def memory_to_reveal
    memory_resource.memory if memory_resource&.memory&.anonymous? && !memory_resource.perspective?
  end

  def raised_by_shown_to?(user) = user.present? && (user == requester || handled_by?(user))

  # An author's "kept", or their silence past the 3 days, lets the requester take it to the admins, once:
  # after that it is the admins' request.
  def escalatable?(now: Time.current)
    to_author? && (outcome_kept? || (open? && due_at <= now))
  end

  # The clock's own step: an author-route request left unanswered past its 3 days goes to the admins.
  def escalate_overdue!(now: Time.current)
    transaction do
      lock!
      next unless open? && to_author? && due_at <= now

      update!(recipients: "admins", escalated_at: now, due_at: now + ANSWER_WITHIN)
      audit!("removal_request.escalated", by: nil, metadata: { "after" => "the author's 3 days" })
    end
  end

  def escalate!(by:)
    transaction do
      lock!
      raise NotEscalatable unless by == requester && escalatable?

      update!(recipients: "admins", escalated_at: Time.current, due_at: ANSWER_WITHIN.from_now,
        outcome: nil, decided_by: nil, decided_at: nil)
      audit!("removal_request.escalated", by: by, metadata: {})
    end
  end

  # An anonymous memory's request an admin relayed, until its author answers it.
  def awaiting_relayed_answer? = open? && to_admins? && relayed_at.present? && author_kept_at.nil?

  # The relayed author's answer: "removed" settles it; "kept", with a note, hands it back to the admins, who
  # decide. Neither names the author, on the request or in the log, so answering never says who wrote it.
  def answer_relayed!(answer, by:, note: nil)
    raise ArgumentError, "answer must be kept or removed" unless %w[kept removed].include?(answer)

    transaction do
      lock!
      raise AlreadyDecided unless open?
      raise NotTheirsToAnswer unless awaiting_relayed_answer? && by&.id == resource_author_id

      if answer == "removed"
        update!(outcome: "removed", decided_at: Time.current, decided_by: nil)
        memory_resource&.hide!
        audit!("removal_request.decided", by: nil, metadata: { "outcome" => "removed", "answered_by" => "the author" })
      else
        update!(author_kept_at: Time.current, author_note: note.presence)
      end
    end
  end

  # For a request the author was asked first, or relayed to them: their "kept", its date and their note, or
  # their silence.
  def author_history
    return unless escalated_at || relayed_at

    AuthorHistory.new(asked_at: created_at, answer: author_kept_at ? "kept" : "no answer", answered_at: author_kept_at, note: author_note)
  end

  # A page routing many items passes one Routing; an act passes none, so it re-reads who handles it.
  def handlers(routing: nil)
    answered_by_admins? ? (routing || Moderation::Routing.new(workspace)).handlers(involving: involved_ids(routing: routing)) : []
  end

  def handled_by?(user, routing: nil) = user.present? && handlers(routing: routing).include?(user)

  # Who sees "removal requested" on the resource while it is open.
  def shown_to?(user)
    (user&.id == resource_author_id && reaches_author?) || handled_by?(user)
  end

  # The author may add a note to their "kept", which goes with the request if it is taken to the admins.
  def decide!(outcome, by:, note: nil)
    while_open(answered_by: by) do
      update!(outcome: outcome, decided_by: by, decided_at: Time.current)
      update!(author_kept_at: decided_at, author_note: note.presence) if to_author? && outcome_kept?
      outcome_removed? ? memory_resource&.hide! : memory_resource&.bring_back!
      audit!("removal_request.decided", by: by, metadata: { "outcome" => outcome, "decided_by" => by.id })
    end
  end

  def hide_now!(by:)
    while_open(handled_by: by) do
      update!(hid_at: hid_at || Time.current)
      memory_resource&.hide!
      audit!("removal_request.hidden", by: by, metadata: { "hidden_by" => by.id })
    end
  end

  def relay!(by:)
    while_open(handled_by: by) do
      update!(relayed_at: Time.current)
      audit!("removal_request.relayed", by: by, metadata: { "relayed_by" => by.id })
    end
  end

  # The resource purged: settled as removed, by nobody, so the clock never takes it to the admins.
  def settle_by_removal!
    transaction do
      lock!
      next unless open?

      update!(outcome: "removed", decided_at: Time.current, decided_by: nil)
      audit!("removal_request.decided", by: nil, metadata: { "outcome" => "removed", "settled_by" => "purge" })
    end
  end

  private

  # Under the row lock, so an answer or escalation landing first is seen, and the audit row rolls back
  # with the act. The route is re-read too: once with the admins, the author no longer answers.
  def while_open(answered_by: nil, handled_by: nil)
    transaction do
      lock!
      raise AlreadyDecided unless open?
      raise NotTheirsToAnswer if answered_by && !answerable_by?(answered_by)
      raise NotTheirsToAnswer if handled_by && !handled_by?(handled_by)

      yield
    end
  end

  def answerable_by?(user) = to_author? ? user.id == resource_author_id : handled_by?(user)

  def hide_it_from_the_requester
    PersonalHide.find_or_create_by!(user: requester, memory_resource: memory_resource) if hide_from_me
  end

  def take_from_the_resource
    return unless memory_resource

    self.workspace = memory_resource.memory.workspace
    self.resource_author = memory_resource.contributor
    self.hidden_author = memory_resource.memory.author if memory_resource.memory.anonymous?
    self.anonymous = memory_resource.credit.anonymous?
  end

  def send_anonymous_through_admins
    self.recipients = "admins" if memory_resource && anonymous_author?
  end

  def start_the_clock
    self.due_at ||= ANSWER_WITHIN.from_now
  end

  def requester_sees_it
    return if requester.nil?
    return if memory_resource && MemoryResource.visible_to(requester, counting_hidden_for_me: true).exists?(memory_resource.id)

    errors.add(:memory_resource, :not_visible)
  end

  def not_their_own
    errors.add(:memory_resource, :your_own) if requester_id.present? && requester_id == memory_resource&.contributor_id
  end
end
