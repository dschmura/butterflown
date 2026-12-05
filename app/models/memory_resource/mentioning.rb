class MemoryResource < ApplicationRecord
  # Mentioning a person or a typed name on this resource. See /docs/developer/mentions.
  module Mentioning
    extend ActiveSupport::Concern

    included do
      has_many :mentions, dependent: :delete_all
    end

    # Returns the mention, persisted or carrying its errors.
    def mention(by:, person: nil, name: nil)
      mentions.create(mentioned_by: by, mentioned_user: person, typed_name: name, state_changed_at: Time.current, **opening_state(person, by))
    end

    private

    # Someone who blocked them gets nothing to answer, and the name stays off while the block holds.
    def opening_state(person, mentioned_by)
      return { state: "unnamed" } if person && Mention.blocked?(blocker: person, blocked: mentioned_by, community: memory.workspace)
      return { state: "approved" } if person.nil? || person == mentioned_by || okay_appearing?(person)

      { state: "pending", expires_at: (memory.visibility == "only_me" ? nil : Mention::ANSWER_WITHIN.from_now) }
    end

    def okay_appearing?(person)
      memory.workspace.memberships.kept.find_by(user: person)&.mention_setting == "okay"
    end
  end
end
