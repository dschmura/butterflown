# One person agreeing to one version of the code of conduct: at sign-up (no community) or on joining one.
class CodeOfConductAcceptance < ApplicationRecord
  belongs_to :user
  belongs_to :workspace, optional: true

  attribute :version, :string, default: -> { CodeOfConduct::VERSION }
  validates :version, presence: true

  scope :current, -> { where(version: CodeOfConduct::VERSION) }
end
