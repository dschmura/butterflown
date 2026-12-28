module Operations
  # create? answers both approve and decline: each is a nested resource's create.
  class LongerVideoRequestPolicy < BasePolicy
    def show?    = false
    def update?  = false
    def destroy? = false
  end
end
