# One person agreeing to the code of conduct on joining one community. Signing in is users.code_of_conduct_accepted_at.
class CodeOfConductAcceptance < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  attribute :version, :string, default: -> { CodeOfConduct.version }
  validates :version, presence: true
end
