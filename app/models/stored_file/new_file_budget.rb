class StoredFile < ApplicationRecord
  module NewFileBudget
    LIMIT = 20
    WINDOW = 3.minutes
    # The upload route's rate_limit counts under this scope, so its key is the one spend uses.
    SCOPE = "new-stored-files"

    # One atomic increment takes the files, and a spend that goes over gives them back, so two saves never both take the last ones.
    def self.spend(user, count)
      return true if count.zero?

      key = key_for(user)
      # Fails open, as Rails' rate_limit does: a store that is down or null answers nil, which lets the write through.
      return true if Rails.cache.increment(key, count, expires_in: WINDOW).to_i <= LIMIT

      give_back(user, count)
      false
    end

    def self.give_back(user, count) = Rails.cache.decrement(key_for(user), count, expires_in: WINDOW)

    # The key Rails' rate_limit builds from a scope and the user's id.
    def self.key_for(user) = [ "rate-limit", SCOPE, user.id ].join(":")
  end
end
