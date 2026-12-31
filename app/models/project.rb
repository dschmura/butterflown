class Project < ApplicationRecord
  include Discardable
  include Purgeable
  include Archivable
  include Tenanted
  include Trackable
  include Broadcastable
  include Sluggable
  include HoldsFiles

  class NotAnImage < StandardError; end
  class LogoTooLarge < StandardError; end

  belongs_to :created_by, class_name: "User"
  has_many :project_memberships, dependent: :destroy
  has_many :users, through: :project_memberships
  has_many :invitations, as: :invitable, dependent: :destroy
  has_many :resources, dependent: :destroy
  has_many :client_accesses, dependent: :destroy
  has_one_attached :logo

  attribute :enabled_tools, :json, default: nil

  before_create :default_enabled_tools

  validates :name, presence: true, length: { maximum: 255 }
  validates :logo,
    content_type: IMAGE_CONTENT_TYPES,
    size: { less_than: 5.megabytes }
  validates :slug, presence: true, uniqueness: { scope: :workspace_id }
  validate :workspace_has_project_capacity, on: :create

  # The real capacity guard is post-INSERT; the pre-flight lock! is a no-op across SQLite connections.
  # See /docs/developer/architecture (Concurrency).
  after_create :enforce_project_capacity_invariant

  # A project is visible to external clients only while it — and its
  # workspace — are kept and the workspace is not suspended (locked).
  # Archived (project OR workspace) still shows: archived keeps existing
  # collaborators, and clients are collaborators on a specific project.
  scope :client_accessible, -> {
    kept.where(workspace: Workspace.kept.not_suspended)
  }

  attribute :pinned_by_me, :boolean
  attribute :member_of, :boolean

  # A LEFT JOIN, so a manager still sees the projects they are not a member of.
  scope :pinned_first_for, ->(user) {
    joins(sanitize_sql_array([ "LEFT JOIN project_memberships my_membership " \
      "ON my_membership.project_id = projects.id AND my_membership.user_id = ?", user.id ]))
      .select("projects.*", "my_membership.pinned AS pinned_by_me", "my_membership.id IS NOT NULL AS member_of")
      .order(Arel.sql("COALESCE(my_membership.pinned, 0) DESC"), :name)
  }

  def to_param
    slug
  end

  def initials
    name.split.map(&:first).take(2).join.upcase
  end

  # See Workspace#status — Project has no suspended branch (Suspendable is
  # workspace-only; a locked workspace gates everything inside it).
  def status
    case [ discarded_at, archived_at ]
    in [ Time, * ]  then :discarded
    in [ _, Time ]  then :archived
    else                 :active
    end
  end

  # Guarded like Workspace's mutators (see comments there). The suspended
  # guard reads through the association — lock! clears the association
  # cache, so workspace.suspended? re-reads committed state under the lock.
  def archive!
    transaction do
      lock!
      next if archived?
      raise Suspendable::SuspendedError if workspace.suspended?
      super
    end
  end

  def unarchive!
    transaction do
      lock!
      next unless archived?
      raise Suspendable::SuspendedError if workspace.suspended?
      super
    end
  end

  def discard!(at: Time.current)
    transaction do
      lock!
      next if discarded?
      raise Suspendable::SuspendedError if workspace.suspended?
      super
    end
  end

  def undiscard!
    raise ParentDiscarded, "bring back workspace #{workspace_id} first" if workspace.discarded?

    super
  end

  def purge_held? = workspace.suspended?

  # Each document in a write of its own, since one for them all would hold SQLite's only writer.
  def purge!(before:)
    resources.find_each { |resource| while_purgeable(before) { resource.destroy! } }
    super
  end

  def tool_enabled?(key)
    (enabled_tools || []).include?(key.to_s)
  end

  # Registry tools that are both implemented and enabled for this project,
  # in registry order — what the project tab bar renders.
  def tools
    ProjectTools::Registry.implemented.select { |tool| tool_enabled?(tool.key) }
  end

  def client?(user)
    client_accesses.kept.exists?(user: user)
  end

  def client_accessible?
    kept? && workspace.kept? && !workspace.suspended?
  end

  def client_visible_resources
    resources.kept.published.where(shared_with_client: true).positioned
  end

  # Whether this user's client access reaches the project right now, as the client area itself decides it.
  def reached_by_client?(user)
    client?(user) && client_accessible? && clientside_enabled?
  end

  # Workspace-wide, because the workspace's project list draws every project's logo. See /docs/developer/stored-files.
  def stored_file_visible_to?(user, _stored_file)
    (kept? && workspace.opens_for?(user)) || reached_by_client?(user)
  end

  # The newest, since an upload releases the earlier logo only once its own bytes are stored.
  def logo_file = stored_files.max_by(&:id)

  def stored_file_limits = { image: { size: 5.megabytes } }

  def upload_logo!(io, by:)
    raise NotAnImage unless StoredFile::Cleaning.image_bytes?(io)
    raise LogoTooLarge if io.size > StoredFile.new(holder: self, workspace:, kind: "image").limit_for(:size)

    hold_sealed!(io, uploader: by, workspace:, kind: "image").tap do |logo|
      StoredFile.current_transaction.after_commit { stored_files.where(id: ...logo.id).destroy_all }
    end
  end

  private

  def broadcast_target
    workspace
  end

  def activity_workspace
    workspace
  end

  def slug_taken?(candidate)
    return false unless workspace
    workspace.projects.where.not(id: id).exists?(slug: candidate)
  end

  def default_enabled_tools
    self.enabled_tools = ProjectTools::Registry.default_keys if enabled_tools.nil?
  end

  def workspace_has_project_capacity
    return unless workspace
    # This is the message, not the guard; lock! is ballast — see enforce_project_capacity_invariant.
    workspace.lock!
    if workspace.at_project_capacity?
      errors.add(:base, :workspace_project_limit)
    end
  end

  # Deliberately re-counts inline rather than calling at_project_capacity?: the new row is
  # already in the count here, so the comparison is a strict `>`. See architecture (Concurrency).
  def enforce_project_capacity_invariant
    return unless workspace_id
    count = Project.where(workspace_id: workspace_id, discarded_at: nil).count
    limit = Workspace.where(id: workspace_id).pick(:max_projects)
    return unless limit && count > limit
    errors.add(:base, :workspace_project_limit)
    raise ActiveRecord::RecordInvalid, self
  end
end
