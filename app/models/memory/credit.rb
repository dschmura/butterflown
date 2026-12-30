class Memory
  # Who a memory or resource is credited to: a member, with their membership, a former one with or without a name, or
  # no one. An anonymous credit carries neither label nor membership, which would say something about its author.
  Credit = Data.define(:name, :former_member, :membership_id) do
    def initialize(name:, former_member:, membership_id: nil) = super

    def self.of(person, community:, anonymous: false)
      return new(name: nil, former_member: false) if anonymous

      membership = community.memberships.loaded? ? community.memberships.find { it.user_id == person.id } : community.memberships.find_by(user: person)
      return new(name: person.full_name, former_member: false, membership_id: membership.id) if membership&.kept?

      new(name: (person.full_name unless membership&.name_removed?), former_member: true)
    end

    # From the name shown, so a name that isn't gives none.
    def initials = name && name.split.values_at(0, -1).uniq.map { |word| word[0].upcase }.join

    def former_member? = former_member
    def anonymous? = name.nil? && !former_member
  end
end
