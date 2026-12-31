# Destroys documents, projects and workspaces deleted long enough ago, which is what frees their files' space.
# See /docs/developer/architecture (Deletion).
class PurgeDeletedRecordsJob < ApplicationJob
  queue_as :low

  # The smallest first, so a workspace is nearly empty by the time its own turn holds the database.
  MODELS = [ Resource, Project, Workspace ].freeze

  def perform
    report_unreadable_setting
    cutoff = DeletedRetention.cutoff or return

    MODELS.each { |model| model.purgeable(cutoff).find_each { |record| purge(record, cutoff) } }
  end

  private

  def purge(record, cutoff)
    record.purge!(before: cutoff)
  rescue StandardError => error
    Rails.error.report(error, handled: true, context: { record: "#{record.class.name}##{record.id}" }, source: "purge_deleted_records")
  end

  def report_unreadable_setting
    problem = DeletedRetention.problem or return

    Rails.error.report(DeletedRetention::Unreadable.new(problem), handled: true, source: "purge_deleted_records")
  end
end
