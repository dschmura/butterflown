module PeopleFilterHelper
  # From this many people a list gets a search box above it; a shorter one reads at a glance.
  SEARCH_FROM = 8

  # Each person's name as a list of choices shows it, told apart by their role and the year they joined when two
  # share a name.
  def person_labels(people, community)
    shared = people.group_by(&:full_name).select { |_name, same| same.size > 1 }.values.flatten.map(&:id)
    roles = community.memberships.kept.where(user_id: shared).includes(:role).index_by(&:user_id)
    people.to_h do |person|
      membership = roles[person.id]
      [ person.id, membership ? t("workspaces.memories.form.person_detail", name: person.full_name, role: membership.role.name, year: membership.created_at.year) : person.full_name ]
    end
  end
end
