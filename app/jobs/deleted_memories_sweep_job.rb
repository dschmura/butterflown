# Purges memories 90 days after their author deleted them. See /docs/developer/memories.
class DeletedMemoriesSweepJob < ApplicationJob
  queue_as :low

  def perform
    Memory.purge_deleted
  end
end
