# One person agreeing to the code of conduct on joining one community. Rows with no community are sign-ups from
# before that agreement moved to users.code_of_conduct_accepted_at.
class CodeOfConductAcceptance < ApplicationRecord
  belongs_to :user
  belongs_to :workspace, optional: true

  attribute :version, :string, default: -> { CodeOfConduct.version }
  validates :version, presence: true
end
