module Operations
  class UserPolicy < BasePolicy
    def create?  = false
    def update?  = false
    def destroy? = false
    # A deleted account is a tombstone, with nothing to unlock, suspend or bring back.
    def unlock?  = operator? && !record.deleted?
    # Never an operator: revoke first, so the last-operator arithmetic never runs here. `rails users:suspend`
    # is the break-glass path (/docs/developer/security).
    def suspend?   = operator? && !record.operator? && !record.deleted?
    def unsuspend? = operator? && !record.deleted?
  end
end
