# How a person reads in a community's people and on their page. See /docs/developer/people.
module PeopleHelper
  # The years they were there, as they gave them; nil when they gave none.
  def membership_years(membership)
    arrived = year_given(membership.arrived_year, membership.arrived_year_approximate)
    left = year_given(membership.left_year, membership.left_year_approximate)
    key = { [ true, true ] => :both, [ true, false ] => :arrived, [ false, true ] => :left }[[ arrived.present?, left.present? ]]
    t("workspaces.people.years.#{key}", arrived: arrived, left: left) if key
  end

  # Someone named in your own lists, such as the people you blocked: an account deleted with its name taken off
  # still has a line, as "a former member", the way its memories are credited.
  def name_or_former_member(user) = user.full_name.presence || t("memories.credit.former_member")

  private

  def year_given(year, approximate)
    return if year.blank?

    approximate ? t("workspaces.people.years.around", year: year) : year.to_s
  end
end
