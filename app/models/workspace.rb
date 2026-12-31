class Workspace < ApplicationRecord
  include Discardable
  include Purgeable
  include Archivable
  include Suspendable
  include Trackable
  include Broadcastable
  # `name` stays plaintext while other personal data is encrypted (#902,
  # ruling R3): the slug is the name parameterized, and sits in every URL.
  include Sluggable
  include Branding
  include Admission
  include Memories
  include InvitationMessage
  include HoldsFiles
  include FileLimits
  include Storage

  # Defense in depth behind WorkspacePolicy — covers console/direct-call paths the policy never sees.
  HomeWorkspaceProtectedError = Class.new(StandardError)

  # Raised only from #admit; HomeWorkspaceProtectedError is a lifecycle guard, deliberately not a subclass (#689).
  # Rescue this where every admission outcome is handled alike; rescue the subclasses where they branch.
  AdmissionError = Class.new(StandardError)

  # Non-disclosing by contract: an outsider must not learn which lifecycle state blocked them.
  # See /docs/developer/architecture (Key Concepts).
  NotAdmittableError = Class.new(AdmissionError)
  # Typed so callers never match the humanized validation string (locale edits break it).
  AlreadyMember = Class.new(AdmissionError)
  AtCapacity = Class.new(AdmissionError)

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :invitations, as: :invitable, dependent: :destroy
  has_many :projects, dependent: :destroy
  has_many :embeds, dependent: :destroy
  # Every file it keeps, not only those it holds itself; posters and captions go with their parent.
  has_many :kept_files, -> { where(parent_id: nil) }, class_name: "StoredFile", dependent: :destroy
  # Destroyed in the order declared, and memberships and invitations point at roles.
  has_many :roles, dependent: :destroy

  # :delete_all because ActivityLog#readonly? refuses instance destroy — a reviewed bypass (#921).
  # See /docs/developer/architecture (Activity Tracking).
  has_many :activity_logs, dependent: :delete_all
  has_many :code_of_conduct_acceptances, dependent: :delete_all

  enum :plan, { free: "free", pro: "pro", enterprise: "enterprise" }

  # Composes with the instance-level SignupPolicy.permits_strategy? allowlist. See /docs/developer/presets.
  enum :join_policy, { invite: "invite", open_link: "open_link" }, default: "invite"

  enum :default_member_preset, Membership::Preset::PRESETS.index_by(&:itself), instance_methods: false, scopes: false, validate: true

  has_many :join_links, class_name: "WorkspaceJoinLink", dependent: :destroy

  # Gate for the created notification: .create_owned sets it; seeds, fixtures and signup-time creation stay silent.
  # See /docs/developer/notifications (The actor rule).
  attr_accessor :created_by

  # Never persisted: the operator-create form's owner email. An attribute, not a controller local,
  # so a format error attaches to this field rather than :base.
  attr_accessor :owner_email

  # _commit, not after_create: enqueuing into Solid Queue's SQLite under the primary write lock is a lock-ordering hazard.
  after_create_commit :notify_workspace_created, if: -> { created_by.present? }

  validates :name, presence: true, length: { maximum: 255 }
  validates :slug, presence: true, uniqueness: true
  validates :max_members, numericality: { greater_than: 0 }
  validates :max_projects, numericality: { greater_than: 0 }
  # The admins' welcome, which a new member reads first. See /docs/developer/joining.
  WELCOME_LIMIT = 2000
  validates :welcome, length: { maximum: WELCOME_LIMIT }
  validate :personal_workspaces_are_invite_only
  validate :join_policy_must_be_permitted_by_instance
  # allow_nil, not allow_blank: other creation paths leave owner_email nil, while
  # create_for_owner_email coerces a missing key to "", so the operator path never takes the exemption.
  validates :owner_email, format: { with: User::EMAIL_FORMAT }, allow_nil: true

  def self.broadcast_events
    [ :update ]
  end

  # Time === ActiveSupport::TimeWithZone is true (case-equality is special-cased) — don't "fix" the Time patterns.
  # Display goes through LifecycleHelper#lifecycle_status_label, never status.to_s.
  def status
    case [ discarded_at, suspended_at, archived_at ]
    in [ Time, * ]     then :discarded
    in [ _, Time, * ]  then :suspended
    in [ _, _, Time ]  then :archived
    else                    :active
    end
  end

  # Compared by slug, never a query, so it stays correct whatever the workspace's own lifecycle state.
  def home?
    personal? || (TenancyConfig.shared? && slug == TenancyConfig.shared_workspace_slug)
  end

  # `next`, not `return`: an early exit commits nothing. See /docs/developer/architecture (Concurrency).
  def archive!
    transaction do
      lock!
      next if archived?
      raise HomeWorkspaceProtectedError if home?
      raise Suspendable::SuspendedError if suspended?
      super
    end
  end

  def unarchive!
    transaction do
      lock!
      next unless archived?
      raise Suspendable::SuspendedError if suspended?
      super
    end
  end

  def discard!(at: Time.current)
    transaction do
      lock!
      next if discarded?
      raise HomeWorkspaceProtectedError if home?
      raise Suspendable::SuspendedError if suspended?
      # In-transaction cascade: all or nothing, and it holds the one writer against create_project.
      # Revisit past ~100 max_projects; see /docs/developer/architecture (Concurrency).
      projects.kept.find_each { it.discard!(at:) }
      super
    end
  end

  # With the projects deleted along with it, known by their time; one deleted earlier stays deleted.
  def undiscard!
    transaction do
      together = projects.where(discarded_at:).where.not(discarded_at: nil).to_a
      super
      projects.where(id: together).find_each(&:undiscard!)
    end
  end

  def purge_held? = suspended? || home?

  def to_param
    slug
  end

  def owner
    # detect over preloaded memberships, no per-row query in lists. See /docs/developer/architecture (Owner Lookup).
    ms = memberships.loaded? ? memberships : memberships.includes(:role, :user)
    ms.detect { |m| m.owner? && m.kept? }&.user
  end

  # Whether this user could open the workspace's pages right now, as WorkspaceScoped decides it.
  def opens_for?(user)
    kept? && !suspended? && memberships.kept.exists?(user: user)
  end

  def stored_file_visible_to?(user, _stored_file)
    opens_for?(user)
  end

  def stored_file_cropped?(_stored_file) = true

  # Always a fresh query, even when memberships is loaded. See /docs/developer/architecture (Owner Lookup).
  def owners
    memberships.kept
      .joins(:role)
      .merge(Role.owner)
      .includes(:user)
      .map(&:user)
      .compact
  end

  def identity
    WorkspaceIdentity.new(self)
  end

  def effective_roles
    Role.where(workspace_id: [ nil, id ])
  end

  # Atomic workspace + owner-membership creation (#676): the class-level twin of #create_project.
  # See /docs/developer/architecture (Concurrency).
  def self.create_owned(attrs, owner:)
    workspace = new(attrs)
    workspace.created_by = owner
    transaction do
      if workspace.save
        workspace.memberships.create!(user: owner, role: Role.system_default!("owner"))
      end
    end
    workspace
  end

  # An unknown email makes the operator the owner, and the Owner invitation goes out after the commit.
  # See /docs/developer/operations (The operator becomes the owner) and architecture (Concurrency).
  def self.create_for_owner_email(attrs, operator:)
    # A String, never nil: nil passes allow_nil and bulk_invite! skips blanks, a silent no-invitation handoff.
    attrs = attrs.to_h.symbolize_keys
    attrs[:owner_email] = attrs[:owner_email].to_s.strip
    owner = User.find_by(email_address: attrs[:owner_email])
    workspace = create_owned(attrs, owner: owner || operator)
    if workspace.persisted? && owner.nil?
      Invitation.bulk_invite!(
        workspace: workspace, emails: [ attrs[:owner_email] ],
        role: Role.system_default!("owner"), invited_by: operator
      )
    end
    workspace
  end

  # The one project-creation entry point; only suspended? is guarded — archived workspaces accept new
  # projects (#688). See /docs/developer/architecture (Key Concepts, Concurrency).
  def create_project(attrs, creator:)
    transaction do
      lock!
      raise Suspendable::SuspendedError if suspended?
      project = projects.build(attrs)
      project.created_by = creator
      # Savepoint + bang save, rescued outside the savepoint (#689): a plain save would commit an
      # over-capacity project. See /docs/developer/architecture (Concurrency, capacity checks).
      begin
        transaction(requires_new: true) do
          project.save!
          project.project_memberships.create!(user: creator, role: "creator")
        end
      rescue ActiveRecord::RecordInvalid => e
        # Only the project's own failure is an invalid-form outcome; a membership that cannot be
        # written is a broken assembly and still propagates (pinned in workspace_spec).
        raise unless e.record.equal?(project)
      end
      project
    end
  end

  private

  # A workspace's own audit rows belong to it; Trackable's fallback, Current.workspace, is nil at
  # signup and the previous tenant when a second workspace is created from inside the first (#1084).
  def activity_workspace
    self
  end

  def notify_workspace_created
    WorkspaceCreatedNotifier.with(record: self, creator: created_by).deliver(nil)
  end

  def personal_workspaces_are_invite_only
    return unless personal? && !invite?
    errors.add(:join_policy, :personal_must_be_invite)
  end

  def join_policy_must_be_permitted_by_instance
    return if SignupPolicy.permits_strategy?(join_policy)
    errors.add(:join_policy, :not_permitted_by_instance)
  end
end
