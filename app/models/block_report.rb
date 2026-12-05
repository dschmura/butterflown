# A blocker choosing to tell the admins about a block, with a reason. Without one, admins never learn
# who blocked whom. It outlives the block: the admins were told. See /docs/developer/moderation.
class BlockReport < ApplicationRecord
  include Tenanted
  include Moderation::Handled

  REASONS = %w[harassment unwanted_contact something_they_posted other].freeze
  NOTE_LIMIT = 2_000

  belongs_to :reporter, class_name: "User"
  belongs_to :reported, class_name: "User"

  encrypts :note

  enum :reason, REASONS.index_by(&:itself), validate: true

  validates :note, length: { maximum: NOTE_LIMIT }
  validate :a_block_behind_it, on: :create

  def involved = [ reporter, reported ]

  # The same, by id, for a page routing many items without loading who they are.
  def involved_ids(routing: nil) = [ reporter_id, reported_id ]

  def raised_by = reporter

  def resolve!(by:) = close!(by: by)

  private

  # An everywhere block made elsewhere counts only while both are still members here.
  def a_block_behind_it
    blocks = Block.where(blocker: reporter, blocked: reported).merge(Block.where(workspace: workspace).or(Block.where(everywhere: true)))
    both_here = workspace && workspace.memberships.kept.where(user: [ reporter, reported ].compact).count == 2
    errors.add(:base, :no_block) unless both_here && blocks.exists?
  end
end
