# frozen_string_literal: true

# Purges files no record holds: those a job stored before it crashed, and a fork's own direct uploads nobody saved.
# They share a disk with the databases, so left alone they could fill it. Two days outlasts any save or run in progress.
class UnattachedBlobsSweepJob < ApplicationJob
  queue_as :low

  GRACE_PERIOD = 2.days

  def perform
    ActiveStorage::Blob.unattached.where(created_at: ..GRACE_PERIOD.ago).find_each(&:purge_later)
  end
end
