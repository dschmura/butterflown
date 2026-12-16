# A Document is a rich-text content wrapper. The table has only id + timestamps —
# all content lives in Action Text's rich_text table (via has_rich_text :body).
# The model exists to satisfy the polymorphic resourceable association on Resource,
# giving documents a dedicated type in the resource hierarchy.
class Document < ApplicationRecord
  include WritesRichTextFiles

  has_rich_text :body
  writes_rich_text_files :body
  has_one :resource, as: :resourceable, dependent: :destroy

  # A document holds files for its body alone, including re-homed ones whose node still names a blob.
  def stored_file_in_rich_text?(_stored_file) = true

  def rehoming_workspace = resource&.project&.workspace

  def rehoming_neighbours(workspace) = [ Document.joins(resource: :project).where(projects: { workspace_id: workspace.id }) ]

  def self.preload_stored_file_visibility(documents)
    ActiveRecord::Associations::Preloader.new(records: documents, associations: { resource: { project: :workspace } }).call
  end

  # Whoever could open their document page today, through that page's own gates. See /docs/developer/stored-files.
  def stored_file_visible_to?(user, _stored_file)
    return false unless resource&.kept?

    project = resource.project
    (project.kept? && project.tool_enabled?(:docs) && project.workspace.opens_for?(user) && project.project_memberships.exists?(user: user)) ||
      (project.reached_by_client?(user) && project.client_visible_resources.exists?(id: resource.id))
  end
end
