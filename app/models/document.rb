# A Document is a rich-text content wrapper. The table has only id + timestamps —
# all content lives in Action Text's rich_text table (via has_rich_text :body).
# The model exists to satisfy the polymorphic resourceable association on Resource,
# giving documents a dedicated type in the resource hierarchy.
class Document < ApplicationRecord
  include HoldsFiles

  has_rich_text :body
  has_one :resource, as: :resourceable, dependent: :destroy

  # Whoever can read the document today: a member of its project, or a client its project shows it to.
  def stored_file_visible_to?(user, _stored_file)
    return false unless resource

    project = resource.project
    project.project_memberships.exists?(user: user) ||
      (project.reached_by_client?(user) && project.client_visible_resources.exists?(id: resource.id))
  end
end
