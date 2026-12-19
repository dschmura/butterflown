# The workspace invite form's submission, and what the sender confirmed about people already invited or who declined.
class InvitationBatch
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :emails, :string
  attribute :role_id, :integer
  attribute :existing, :string
  attribute :confirmed_emails, default: -> { [] }
  attribute :invitee_name, :string
  attribute :note, :string

  attr_accessor :workspace, :invited_by

  validates :emails, presence: true
  validates :invitee_name, length: { maximum: 100 }
  validates :note, length: { maximum: 1000 }
  validate :name_goes_with_one_address

  def self.model_name = ActiveModel::Name.new(self, nil, "Invitation")

  def addresses
    Invitation.parse_email_list(emails).emails.map { |email| Invitation.normalize_value_for(:email, email) }
  end

  def already_invited
    @already_invited ||= Invitation.already_invited_in(workspace: workspace, emails: addresses, invited_by: invited_by)
  end

  def declined
    @declined ||= Invitation.declined_in(workspace: workspace, emails: addresses)
  end

  # Addresses that would get a first invitation: well-formed, not a member, not already invited or declined.
  def new_addresses
    members = workspace.memberships.kept.joins(:user).where(users: { email_address: addresses }).pluck(:email_address)
    addresses.grep(User::EMAIL_FORMAT).uniq - members - already_invited.map(&:email) - declined
  end

  def needs_confirmation?
    to_confirm = already_invited.map(&:email) + declined
    return false if to_confirm.empty?

    existing.blank? || !to_confirm.to_set.subset?(confirmed.to_set)
  end

  def resend? = existing == "resend"

  private

  def name_goes_with_one_address
    errors.add(:invitee_name, :one_address) if invitee_name.present? && addresses.uniq.size > 1
  end

  def confirmed
    Array(confirmed_emails).map { |email| Invitation.normalize_value_for(:email, email) }
  end
end
