class Resource < ApplicationRecord
  include Discardable
  include Purgeable
  include Trackable
  include Broadcastable

  ALLOWED_RESOURCEABLE_TYPES = %w[Document].freeze

  belongs_to :project
  belongs_to :resourceable, polymorphic: true, dependent: :destroy
  belongs_to :created_by, class_name: "User"

  enum :status, { draft: "draft", published: "published" }, default: "draft"

  validates :title, presence: true
  validates :resourceable_type, inclusion: { in: ALLOWED_RESOURCEABLE_TYPES }
  validates :position, numericality: { greater_than_or_equal_to: 0 }

  scope :positioned, -> { order(position: :asc) }
  scope :published, -> { where(status: "published") }

  def undiscard!
    raise ParentDiscarded, "bring back project #{project_id} first" if project.discarded?

    super
  end

  def purge_held? = project.purge_held?

  private

  def broadcast_target
    project
  end

  def activity_workspace
    project&.workspace
  end
end
