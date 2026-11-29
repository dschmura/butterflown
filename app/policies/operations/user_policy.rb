module Operations
  class UserPolicy < BasePolicy
    def create?  = false
    def update?  = false
    def destroy? = false
    def unlock?  = operator?
    # Never an operator (revoke first; `rails users:suspend` is the break-glass path, /docs/developer/security),
    # nor a deleted account, a tombstone with nothing to suspend or bring back.
    def suspend?   = operator? && !record.operator? && !record.deleted?
    def unsuspend? = operator? && !record.deleted?
  end
end
