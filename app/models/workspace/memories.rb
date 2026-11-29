class Workspace < ApplicationRecord
  # The community's memories, and the one way a new one is posted.
  module Memories
    extend ActiveSupport::Concern

    included do
      has_many :memories, dependent: :destroy
    end

    # Who an author may share a memory with by name: current members, less themselves and anyone blocked
    # either way, here or everywhere.
    def people_to_name(by:)
      near = Block.where(workspace: self).or(Block.where(everywhere: true))
      User.where(id: memberships.kept.select(:user_id)).where.not(id: by.id)
        .where.not(id: near.where(blocker_id: by.id).select(:blocked_id))
        .where.not(id: near.where(blocked_id: by.id).select(:blocker_id))
    end

    # An unsaved memory by this author, here: what the form starts from and what the policy is asked about.
    def draft_memory(by:) = Memory.new(workspace: self, author: by)

    def accepts_new_memories?
      !(archived? || discarded? || suspended?)
    end

    # Returns the memory, persisted or carrying its errors. Resources are hashes of
    # MemoryResource attributes; each is credited to the author.
    def post_memory(author:, resources:, **attrs)
      memory = memories.build(attrs.merge(author: author))
      resources.each { |resource| memory.resources.build(resource.merge(contributor: author)) }

      transaction do
        lock! # serializes with archive and suspend, so the read-only check sees committed state
        memory.save
      end
      memory
    end
  end
end
